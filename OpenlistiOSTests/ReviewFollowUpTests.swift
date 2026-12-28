//
//  ReviewFollowUpTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

/// Follow-ups across the iPhone's pages: Focus running its rounds and breaks,
/// Spotlight in step with the setting, the repeat question, File all, the
/// suggested steps' card, the morning walk, the repeat choices, a list's
/// cover and Move, the badge, and Export, against the mockups' Wednesday.
@MainActor
struct ReviewFollowUpTests {
    private func day(_ offset: Int, _ phone: TestPhone) -> Date {
        let calendar = phone.env.settings.calendar
        return calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: phone.env.now))!
    }

    // MARK: Focus (PhoneFocus)

    /// The fixture's work under way, with Focus open on it.
    private func focusOnOKRs() throws -> (TestPhone, Block) {
        let phone = try TestPhone(seeded: true)
        let okrs = try #require(phone.task("Draft Q3 OKRs"))
        #expect(phone.env.calendar.activeSession?.taskID == okrs.id)
        phone.env.focus.open(okrs.id)
        #expect(phone.env.focus.taskID == okrs.id)
        return (phone, okrs)
    }

    private func lastPause(of task: Block, _ phone: TestPhone) -> WorkSession? {
        phone.store.workSessions(taskID: task.id).filter { $0.occurrenceID == task.occurrenceID }.lastPause
    }

    private func round(_ number: Int, endingAt end: Date) -> Pomodoro {
        Pomodoro(round: number, phase: .focus, start: end.addingTimeInterval(-Pomodoro.focusLength), end: end)
    }

    @Test func aRoundsEndPausesForItsBreak() throws {
        let (phone, okrs) = try focusOnOKRs()
        let now = phone.env.now
        for number in 1...3 {
            if phone.env.calendar.activeSession == nil { #expect(phone.env.actions.startWork(okrs)) }
            let at = now.addingTimeInterval(Double(number) * 60)
            phone.env.focus.roundEnded(round(number, endingAt: at), now: at)
            #expect(phone.env.calendar.activeSession == nil, "Round \(number)'s end pauses the work")
            #expect(lastPause(of: okrs, phone)?.pauseReason == Pomodoro.breakReason)
            #expect(phone.env.focus.pomodoro(for: okrs.id, at: at)?.phase == .rest)
        }
        #expect(phone.env.focus.taskID == okrs.id, "A break keeps Focus on its task")
    }

    @Test func theFourthRoundsEndPausesForGood() throws {
        let (phone, okrs) = try focusOnOKRs()
        let now = phone.env.now
        phone.env.focus.roundEnded(round(4, endingAt: now), now: now)
        #expect(phone.env.calendar.activeSession == nil)
        #expect(lastPause(of: okrs, phone)?.pauseReason == "Paused")
        #expect(phone.env.tray.message?.text == "Focus done · 4 rounds")
    }

    @Test func aRoundEndLongGoneIsOnlyReadAgain() throws {
        let (phone, okrs) = try focusOnOKRs()
        let now = phone.env.now
        phone.env.focus.roundEnded(round(1, endingAt: now.addingTimeInterval(-60)), now: now)
        #expect(phone.env.calendar.activeSession?.taskID == okrs.id, "An end a minute stale on wake isn't a break")
    }

    /// A round's timer can run late, and the calendar's tick reads the work
    /// again before it.
    @Test func aRoundReadAgainAsItRunsOutStillGetsItsBreak() async throws {
        nonisolated(unsafe) var now = TestClock.mockupNow
        let phone = try TestPhone(seeded: true, clock: AppClock(isPinned: true) { now })
        let okrs = try #require(phone.task("Draft Q3 OKRs"))
        let end = try #require(phone.env.focus.pomodoro(for: okrs.id, at: now)).end
        now = end.addingTimeInterval(-0.2)
        phone.env.focus.open(okrs.id)
        now = end.addingTimeInterval(1)
        phone.env.calendar.onWidgetStateChange?()
        #expect(phone.env.calendar.activeSession?.taskID == okrs.id)
        try await waitUntil { phone.env.calendar.activeSession == nil }
        #expect(lastPause(of: okrs, phone)?.pauseReason == Pomodoro.breakReason)
        #expect(phone.env.focus.pomodoro(for: okrs.id, at: now)?.phase == .rest)
    }

    @Test func aBreaksEndResumesOnlyTheWorkStillOnIt() throws {
        let (phone, okrs) = try focusOnOKRs()
        let now = phone.env.now
        phone.env.focus.roundEnded(round(2, endingAt: now), now: now)
        let rest = try #require(phone.env.focus.pomodoro(for: okrs.id, at: now))
        #expect(rest.phase == .rest)
        // Run out with no one here: held, as the widgets show it.
        phone.env.focus.breakEnded(rest, now: rest.end.addingTimeInterval(90))
        #expect(phone.env.calendar.activeSession == nil)
        // On time: the work goes on.
        phone.env.focus.breakEnded(rest, now: rest.end)
        #expect(phone.env.calendar.activeSession?.taskID == okrs.id)
    }

    @Test func aBreakOvertakenDoesntResume() throws {
        let (phone, okrs) = try focusOnOKRs()
        let now = phone.env.now
        let calendar = phone.env.calendar
        phone.env.focus.roundEnded(round(2, endingAt: now), now: now)
        let rest = try #require(phone.env.focus.pomodoro(for: okrs.id, at: now))
        // Played and paused again since (here or on another device): no longer the break.
        #expect(calendar.start(task: okrs, now: now.addingTimeInterval(60)))
        calendar.pause(now: now.addingTimeInterval(120))
        phone.env.focus.breakEnded(rest, now: rest.end)
        #expect(calendar.activeSession == nil)
        #expect(lastPause(of: okrs, phone)?.pauseReason == "Paused")
    }

    @Test func focusEndsWithItsWork() throws {
        let (phone, okrs) = try focusOnOKRs()
        phone.env.actions.complete([okrs])
        phone.env.focus.sync()
        #expect(phone.env.focus.taskID == nil, "Done, Focus has nothing to run")
        #expect(phone.defaults.string(forKey: PhoneFocus.savedKey) == nil)
    }

    // MARK: Spotlight and Siri

    @Test func spotlightFollowsTheSettingAndLeavesWaitingMeetingsOut() async throws {
        let phone = try TestPhone(seeded: true)
        let settings = AppSettings(defaults: phone.defaults)
        settings.indexesTasksInSpotlight = true
        let recorded = RecordedSpotlight()
        let spotlight = SpotlightIndex(store: phone.store, settings: settings, index: recorded)
        let piranesi = try #require(phone.task("Start Piranesi"))
        piranesi.note = String(repeating: "a", count: 500)
        // A meeting's notes still waiting in the Inbox.
        let meeting = TaskList(title: "Ops sync")
        meeting.inboxWaitingSince = phone.env.now
        phone.store.context.insert(meeting)
        let actionItem = phone.store.appendBlock(kind: .task, text: "Send the ops notes", to: DocumentContext(listID: meeting.id))
        phone.store.save()
        await spotlight.flushed()
        #expect(recorded.indexed[piranesi.id.uuidString]?.note.count == 300, "Notes are cut to 300 characters")
        #expect(recorded.indexed[actionItem.id.uuidString] == nil, "A waiting meeting's tasks aren't indexed")
        // Turned off between two refreshes: whichever lands last, nothing stays.
        spotlight.refresh()
        settings.indexesTasksInSpotlight = false
        spotlight.refresh()
        #expect(spotlight.flush())
        #expect(recorded.indexed.isEmpty)
    }

    @Test func spotlightIsLeftAloneInTests() throws {
        let phone = try TestPhone(seeded: true)
        #expect(phone.env.spotlight == nil, "Only the app's own environment, outside review sessions, indexes")
    }

    // MARK: The repeat question

    @Test func aRepeatMovedToATimeKeepsIt() throws {
        let phone = try TestPhone(seeded: true)
        let calendar = phone.env.settings.calendar
        let planters = try #require(phone.task("Ask Mika to water the planters"))
        let fridayAtThree = try #require(calendar.date(bySettingHour: 15, minute: 0, second: 0, of: day(2, phone)))
        let question = try #require(RepeatMoveRequest(task: planters, to: fridayAtThree, includesTime: true, calendar: calendar))
        #expect(question.target.includesTime && question.target.date == fridayAtThree)
        #expect(phone.store.moveOccurrence(planters, to: question.target, fromNowOn: false, now: phone.env.now))
        #expect(planters.includesTime && planters.dueDate == fridayAtThree)
    }

    @Test func aRepeatQuestionOvertakenIsntAsked() async throws {
        let phone = try TestPhone(seeded: true)
        let planters = try #require(phone.task("Ask Mika to water the planters"))
        let actions = phone.env.actions
        // A newer question replaces one still on its way.
        actions.schedule([planters], on: day(2, phone))
        actions.schedule([planters], on: day(1, phone))
        try await waitUntil { !actions.asksRepeatMove }
        #expect(actions.pendingRepeatMove?.to == day(1, phone))
        actions.pendingRepeatMove = nil
        // Its task changed meanwhile: nothing to ask.
        actions.schedule([planters], on: day(2, phone))
        #expect(actions.asksRepeatMove)
        phone.store.setDueDate(day(3, phone), for: planters)
        try await waitUntil { !actions.asksRepeatMove }
        #expect(actions.pendingRepeatMove == nil)
    }

    // MARK: File all

    private func plans(_ phone: TestPhone) -> [(id: UUID, suggestion: InboxSuggestion)] {
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let library = NextLibrary(lists: phone.store.allLists(includeArchived: true), sections: phone.store.allSections(),
                                  labels: phone.store.allLabels(), tasks: phone.store.tasksInOutlineOrder())
        return library.inboxQueue(triage: phone.env.triage, closing: [], now: now).compactMap { task in
            library.inboxSuggestion(for: task, now: now, calendar: calendar).map { (task.id, $0) }
        }
    }

    private func inboxQueue(_ phone: TestPhone) -> [Block] {
        let library = NextLibrary(lists: phone.store.allLists(includeArchived: true), sections: phone.store.allSections(),
                                  labels: phone.store.allLabels(), tasks: phone.store.tasksInOutlineOrder())
        return library.inboxQueue(triage: phone.env.triage, closing: [], now: phone.env.now)
    }

    @Test func fileAllNeedsDestinationsAndAnUneditedCard() throws {
        let phone = try TestPhone(seeded: true)
        let queue = inboxQueue(phone)
        let lists = phone.store.allLists()
        let library = NextLibrary(lists: lists, sections: [], labels: [], tasks: queue)
        let onlyInbox = NextLibrary(lists: lists.filter(\.isSystemInbox), sections: [], labels: [], tasks: queue)
        #expect(FilingScreen.canFileAll(queue, draft: TriageDraft(), library: library))
        #expect(!FilingScreen.canFileAll(queue, draft: TriageDraft(), library: onlyInbox))
        #expect(!FilingScreen.canFileAll(queue, draft: TriageDraft(when: .someday), library: library))
        #expect(!FilingScreen.canFileAll(queue, draft: TriageDraft(listID: UUID()), library: library))
    }

    @Test func fileAllIsOneStepTheAppsUndoTakesBack() async throws {
        let phone = try TestPhone(seeded: true)
        let session = phone.env.triage
        session.begin()
        var plans = plans(phone)
        #expect(plans.count >= 2)
        // One filed from its card first, which File all's Undo leaves filed.
        let first = plans.removeFirst()
        _ = try phone.store.moveSelection([first.id], to: first.suggestion.listID)
        session.finish(first.id)
        let changes = PhoneActions.partsUndoManager()
        let filed = await FilingScreen.file(plans, env: phone.env, changes: changes).filed
        #expect(filed.count == plans.count)
        phone.env.actions.reportParts("Filed \(filed.count) as suggested", changes: changes) { session.undeal(filed) }
        #expect(session.reviewed(queue: inboxQueue(phone)) == filed.count + 1)
        // Shake or ⌘Z: the same Undo as the tray's.
        phone.env.actions.undoLatest()
        let queue = inboxQueue(phone)
        #expect(Set(filed).isSubset(of: Set(queue.map(\.id))), "Every capture File all filed is back in the Inbox")
        #expect(session.reviewed(queue: queue) == 1, "The card filed before still counts")
    }

    @Test func fileAllStopsWhenItsScreenGoes() async throws {
        let phone = try TestPhone(seeded: true)
        let plans = plans(phone)
        #expect(plans.count >= 2)
        let changes = PhoneActions.partsUndoManager()
        let filing = Task {
            await FilingScreen.file(plans, env: phone.env, changes: changes) {
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        #expect(await filing.value.filed.count == 1)
    }

    @Test func fileAllDatesOnlyWhatItMoved() async throws {
        let phone = try TestPhone(seeded: true)
        let first = try #require(plans(phone).first)
        let task = try #require(phone.store.block(id: first.id))
        let due = task.dueDate
        // A list that isn't there any more: nothing moves, so nothing is dated.
        let gone = InboxSuggestion(listID: UUID(), listTitle: "Gone", when: .day(day(3, phone)))
        let next = try #require(plans(phone).dropFirst().first)
        let changes = PhoneActions.partsUndoManager()
        var beats = 0
        let skipped = await FilingScreen.file([(first.id, gone), (next.id, gone)], env: phone.env, changes: changes) { beats += 1 }
        #expect(skipped.message == "Couldn’t file 2 tasks")
        #expect(beats == 0 && !changes.canUndo)
        let result = await FilingScreen.file([(first.id, gone), next], env: phone.env, changes: changes) { beats += 1 }
        #expect(beats == 1)
        #expect(result.filed == [next.id])
        #expect(result.message == "Filed 1, skipped 1")
        #expect(task.dueDate == due)
    }

    // MARK: Suggested steps

    @Test func aCardSettlesOnce() {
        var picks = StepPicks(steps: ["Book flights", "Find a hotel", "Plan the days"])
        picks.toggle("Book flights")
        picks.drop("Find a hotel")
        #expect(!picks.isDecided)
        picks.toggle("Plan the days")
        #expect(picks.isDecided)
        #expect(picks.settle(keepingLeft: true) == ["Book flights", "Plan the days"])
        #expect(picks.settle(keepingLeft: true) == nil, "Keep all after the beat adds nothing twice")
        picks.toggle("Find a hotel")
        #expect(!picks.kept.contains("Find a hotel"), "Nothing changes once it has settled")
        var dismissed = StepPicks(steps: ["Call the bakery"])
        #expect(dismissed.settle(keepingLeft: false) == [])
    }

    // MARK: The morning

    @Test func theWalkPassesOverWhatsGone() throws {
        let phone = try TestPhone(seeded: true)
        let leftovers = phone.store.leftoverTasks(now: phone.env.now, calendar: phone.env.settings.calendar)
        #expect(leftovers.count == 3)
        let queue = leftovers.map(\.id)
        _ = phone.store.trashBlocks([leftovers[0]])
        #expect(MorningWalk.next(in: queue, store: phone.store) == leftovers[1].id, "A deleted task isn't walked")
        #expect(MorningWalk.after(leftovers[1].id, in: queue) == [leftovers[2].id],
                "Once a step goes, it and any passed over before it leave the queue")
        // The step on show goes while showing: the next isn't taken with it.
        #expect(MorningWalk.after(leftovers[0].id, in: queue) == [leftovers[1].id, leftovers[2].id])
    }

    @Test func moveAllLeavesWhatsClosing() throws {
        let phone = try TestPhone(seeded: true)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let leftovers = phone.store.leftoverTasks(now: now, calendar: calendar)
        let ticked = try #require(leftovers.first)
        #expect(phone.store.moveLeftoversToToday(now: now, excluding: [ticked.id]) == leftovers.count - 1)
        #expect(phone.store.leftoverTasks(now: now, calendar: calendar).map(\.id) == [ticked.id])
    }

    // MARK: Repeat choices

    @Test func aYearlyRepeatShowsAsOne() {
        let calendar = Calendar(identifier: .gregorian)
        let wednesday = calendar.date(from: DateComponents(year: 2026, month: 9, day: 23))!
        #expect(RepeatRemindSheet.kind(of: .yearly) == .yearly)
        let titles = { (rule: Recurrence?) in
            RepeatRemindSheet.choices(for: rule, due: wednesday, now: wednesday, calendar: calendar).map(\.title)
        }
        #expect(titles(.yearly).last == "Every year")
        #expect(!titles(.monthly).contains("Every year"), "Only a yearly task has the row")
        // Every month from a yearly rule changes it, keeping its pause.
        var yearly = Recurrence.yearly
        yearly.isPaused = true
        let monthly = RepeatRemindSheet.rule(for: .monthly, replacing: yearly, due: wednesday, now: wednesday, calendar: calendar)
        #expect(monthly?.frequency == .monthly && monthly?.isPaused == true)
    }

    @Test func aDayTappedKeepsThePause() {
        var daily = Recurrence.daily
        daily.isPaused = true
        daily.anchor = .completionDate
        let weekly = RepeatRemindSheet.weekly(on: [2, 4], replacing: daily)
        #expect(weekly.frequency == .weekly && weekly.weekdays == [2, 4])
        #expect(weekly.isPaused && weekly.anchor == .completionDate)
    }

    // MARK: A list's cover and Move

    @Test func aPhotoCoverKeepsItsNameReadable() {
        #expect(OLColorMath.contrast(ListAppearanceSheet.photoShadeHex, 0xFFFFFF) >= 4.5,
                "White words over a white photo under the shade")
    }

    @Test func movingAListCanBeUndone() throws {
        let phone = try TestPhone(seeded: true)
        let reading = try #require(phone.list("Reading"))
        let home = try #require(phone.list("Home"))
        let before = reading.parentListID
        let undo = UndoManager()
        #expect(ListAppearanceSheet.move(reading, under: home.id, store: phone.store, undoManager: undo))
        #expect(reading.parentListID == home.id)
        undo.undo()
        #expect(reading.parentListID == before)
        undo.redo()
        #expect(reading.parentListID == home.id)
    }

    // MARK: The badge

    @Test func theBadgeIsWrittenInTurn() async {
        final class Writes {
            var counts: [Int] = []
            weak var writer: PhoneBadgeWriter?
        }
        let writes = Writes()
        let writer = PhoneBadgeWriter { count in
            if count == 1 {
                // Both changes arrive during the first write.
                writes.writer?.set(2)
                writes.writer?.set(3)
            }
            writes.counts.append(count)
            return true
        }
        writes.writer = writer
        writer.set(1)
        await writer.settled()
        #expect(writes.counts == [1, 3], "The newest count waiting lands last; the one it replaced never does")
        writer.set(3)
        await writer.settled()
        #expect(writes.counts == [1, 3], "A count already on the badge isn't written again")
    }

    @Test func aBadgeThatDidntTakeIsWrittenAgain() async throws {
        final class Writes { var counts: [Int] = []; var allowed = false }
        let writes = Writes()
        let writer = PhoneBadgeWriter { count in
            writes.counts.append(count)
            return writes.allowed
        }
        writer.set(2)
        await writer.settled()
        writes.allowed = true
        writer.set(2)
        await writer.settled()
        #expect(writes.counts == [2, 2], "A write that failed (not yet allowed) is tried again with the same count")
    }

    // MARK: Export

    @Test func exportHasEveryListOnceAndWaitingMeetings() throws {
        let phone = try TestPhone(seeded: true)
        let store = phone.store
        let meeting = TaskList(title: "Ops sync")
        meeting.inboxWaitingSince = phone.env.now
        store.context.insert(meeting)
        store.appendBlock(kind: .task, text: "Send the ops notes", to: DocumentContext(listID: meeting.id))
        let home = try #require(phone.list("Home"))
        let reading = try #require(phone.list("Reading"))
        #expect(store.moveList(reading, under: home.id))
        store.appendBlock(kind: .task, text: "Shelve the book club picks", to: DocumentContext(listID: reading.id))
        store.save()
        let markdown = SettingsScreen.markdown(store: store)
        #expect(markdown.contains("Send the ops notes"), "A meeting's notes still in the Inbox are exported")
        #expect(markdown.components(separatedBy: "Shelve the book club picks").count == 2, "A nested list is written once")
    }
}

/// Spotlight's index for the tests: what's in it.
nonisolated final class RecordedSpotlight: SpotlightIndexing, @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: SpotlightEntry] = [:]

    var indexed: [String: SpotlightEntry] { lock.withLock { entries } }

    func deleteDomain(_ domain: String, done: @escaping @Sendable () -> Void) {
        lock.withLock { entries = [:] }
        done()
    }

    func delete(_ ids: [String], done: @escaping @Sendable () -> Void) {
        lock.withLock { for id in ids { entries[id] = nil } }
        done()
    }

    func index(_ entries: [SpotlightEntry], domain: String, done: @escaping @Sendable () -> Void) {
        lock.withLock { for entry in entries { self.entries[entry.id.uuidString] = entry } }
        done()
    }
}
