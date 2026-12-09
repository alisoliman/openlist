//
//  InteractionLogicTests.swift
//  OpenlistiOSTests
//

import Foundation
import CoreGraphics
import SwiftData
import Testing
@testable import OpenlistiOS

/// The iPhone's 2030 interactions (milestone 2): finishing a task, the date
/// sheet's changes, selection, the dragged +, voice's outline, search and
/// capture's dates.
@MainActor
struct InteractionLogicTests {
    // MARK: Finishing (`PhoneComplete`)

    /// A row's tick keeps its Undo on the row's countdown: no toast says it
    /// again, and it lands with a tap and the soft click.
    @Test func aRowTickShowsNoSecondUndo() throws {
        let phone = try TestPhone(seeded: true)
        phone.env.settings.playsHaptics = true
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.tick(task)
        #expect(phone.env.actions.isClosing(task.id))
        #expect(phone.env.actions.dwells[task.id] != nil, "The row's countdown has its window")
        #expect(phone.env.tray.message == nil)
        #expect(phone.env.haptics.clicks == 1)
        #expect(phone.env.haptics.lastPlayed == .impact)
        // Its ring takes it back.
        phone.env.actions.tick(task)
        #expect(!phone.env.actions.isClosing(task.id))
        phone.env.actions.settleAll()
        #expect(!task.isCompleted)
    }

    /// A repeat rolls on at once, with no row to dwell on: it keeps the tray.
    @Test func aRepeatTickedOnItsRowKeepsTheTray() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.store.setRecurrence(.daily, for: task)
        phone.env.actions.tick(task)
        #expect(phone.env.tray.message?.actionTitle == "Undo")
    }

    /// Ticking from elsewhere (Task detail) still offers Undo in the tray.
    @Test func aTickAwayFromARowKeepsTheTray() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.toggle(task)
        #expect(phone.env.tray.message?.actionTitle == "Undo")
        #expect(phone.env.haptics.clicks == 0)
    }

    // MARK: The date sheet (`PhoneSwipeDate`)

    @Test func theDateSheetMovesWithAToastAndUndo() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        let now = phone.env.now
        #expect(phone.env.actions.setWhen([task], to: .tomorrow(now: now, calendar: TestClock.calendar), keepsTime: true))
        #expect(task.when.dayOffset(now: now, calendar: TestClock.calendar) == 1)
        let toast = try #require(phone.env.tray.message)
        #expect(toast.text == "Moved to Tomorrow")
        #expect(toast.seconds == PhoneActions.dateToastSeconds)
        phone.env.tray.performAction()
        #expect(task.dueDate == nil)

        #expect(phone.env.actions.setWhen([task], to: .tonight(now: now, calendar: TestClock.calendar)))
        #expect(task.isEvening)
        #expect(phone.env.tray.message?.text == "Moved to Tonight")
        #expect(phone.env.actions.setWhen([task], to: .someday))
        #expect(task.isSomeday && task.dueDate == nil)
        #expect(!phone.env.actions.setWhen([task], to: .someday), "Nothing to change, no toast")
    }

    @Test func theDeadlineRowSetsAndClearsWithUndo() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        let day = try #require(TestClock.calendar.date(byAdding: .day, value: 3, to: phone.env.now))
        #expect(phone.env.actions.setDeadline([task], to: day))
        #expect(task.deadline == TestClock.calendar.startOfDay(for: day))
        #expect(phone.env.tray.message?.text.hasPrefix("Due ") == true)
        phone.env.tray.performAction()
        #expect(task.deadline == nil)
    }

    /// Triage's Tonight is the evening itself, not 18:00.
    @Test func filingForTonightPlansTheEvening() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        let today = TestClock.calendar.startOfDay(for: phone.env.now)
        #expect(phone.env.actions.file(task, to: nil, due: today, evening: true))
        #expect(task.isEvening)
        #expect(!task.includesTime)
        #expect(phone.env.tray.message?.text.hasSuffix("for tonight") == true)
    }

    @Test func captureDatesCarryTonightAndSomeday() {
        let calendar = TestClock.calendar
        let now = TestClock.mockupNow
        let parse = CaptureParse("Pack the bags", reference: now)
        let tonight = CaptureDueDate(.tonight(now: now, calendar: calendar), calendar: calendar)
            .snapshot(parse, defaultDay: nil, calendar: calendar)
        #expect(tonight.isEvening && !tonight.includesTime && tonight.date == calendar.startOfDay(for: now))
        let someday = CaptureDueDate(.someday, calendar: calendar).snapshot(parse, defaultDay: now, calendar: calendar)
        #expect(someday.isSomeday && someday.date == nil)
        let cleared = CaptureDueDate(.unscheduled, calendar: calendar).snapshot(parse, defaultDay: now, calendar: calendar)
        #expect(cleared.date == nil && !cleared.isSomeday)
    }

    // MARK: Selection (`PhoneSelect`)

    @Test func selectionPicksDropsAndKeepsWhatsShown() {
        let selection = PhoneSelection()
        let (a, b, c) = (UUID(), UUID(), UUID())
        selection.begin(in: "screen.today", with: a)
        #expect(selection.isSelecting(in: "screen.today"))
        #expect(!selection.isSelecting(in: "screen.calendar"))
        selection.toggle(b)
        #expect(selection.ids == [a, b])
        selection.toggle(a)
        #expect(selection.ids == [b])
        #expect(selection.pick(c))
        #expect(!selection.pick(c))
        selection.keep([c])
        #expect(selection.ids == [c])
        selection.end()
        #expect(!selection.isActive && selection.count == 0)
    }

    /// The right edge's drag picks the row under the finger, of the page
    /// selecting only.
    @Test func theRightEdgePicksByWhereRowsAre() {
        let selection = PhoneSelection()
        let (top, bottom, other) = (UUID(), UUID(), UUID())
        selection.report(top, in: "screen.today", frame: CGRect(x: 0, y: 100, width: 390, height: 52))
        selection.report(bottom, in: "screen.today", frame: CGRect(x: 0, y: 152, width: 390, height: 52))
        selection.report(other, in: "screen.calendar", frame: CGRect(x: 0, y: 100, width: 390, height: 52))
        #expect(selection.row(at: 120) == nil, "Nothing selects until a page does")
        selection.begin(in: "screen.today")
        #expect(selection.row(at: 120) == top)
        #expect(selection.row(at: 160) == bottom)
        #expect(selection.row(at: 300) == nil)
        #expect(selection.rows(in: "screen.today").map(\.id) == [top, bottom])
        selection.report(top, in: "screen.today", frame: nil)
        #expect(selection.row(at: 120) == nil)
    }

    @Test func pagesSelectByTheirRoutes() {
        let id = UUID()
        #expect(PhoneSelection.scope(for: .today) == "screen.today")
        #expect(PhoneSelection.scope(for: .list(id)) == "screen.list.\(id)")
        #expect(PhoneSelection.scope(for: .lists) == nil)
    }

    // MARK: The dragged + (`PhoneMagicPlus`)

    @Test func theGapFollowsTheFingerWithoutJumping() {
        let rows = (0..<4).map { CGRect(x: 0, y: 100 + CGFloat($0) * 52, width: 390, height: 52) }
        #expect(PhonePlusDrag.gapIndex(for: 90, rows: rows, current: nil) == 0)
        #expect(PhonePlusDrag.gapIndex(for: 140, rows: rows, current: nil) == 1)
        #expect(PhonePlusDrag.gapIndex(for: 400, rows: rows, current: nil) == 4)
        // Open at 1, the rows under it have moved down a gap; where they
        // were still decides, so the gap stays put under the finger.
        let parted = rows.enumerated().map { $0.offset >= 1 ? $0.element.offsetBy(dx: 0, dy: PhonePlusDrag.gap) : $0.element }
        #expect(PhonePlusDrag.gapIndex(for: 140, rows: parted, current: 1) == 1)
        #expect(PhonePlusDrag.gapIndex(for: 200, rows: parted, current: 1) == 2)
    }

    @Test func aDropAddsBetweenRowsOnTheInboxOrNowhere() {
        let drag = PhonePlusDrag()
        let (first, second) = (UUID(), UUID())
        let rows = [(id: first, frame: CGRect(x: 0, y: 100, width: 390, height: 52)),
                    (id: second, frame: CGRect(x: 0, y: 152, width: 390, height: 52))]
        drag.home = CGRect(x: 350, y: 880, width: 60, height: 60)
        drag.inboxZone = CGRect(x: 20, y: 880, width: 180, height: 60)
        drag.lift()
        drag.move(to: CGPoint(x: 200, y: 150), scope: "screen.today", rows: rows, headings: false)
        #expect(drag.target == .gap(scope: "screen.today", before: second, after: first, heading: false))
        drag.move(to: CGPoint(x: 20, y: 150), scope: "screen.list.x", rows: rows, headings: true)
        if case let .gap(_, _, _, heading)? = drag.target { #expect(heading) } else { Issue.record("No gap") }
        drag.move(to: CGPoint(x: 100, y: 900), scope: "screen.today", rows: rows, headings: false)
        #expect(drag.target == .inbox)
        drag.move(to: CGPoint(x: 200, y: 600), scope: "screen.today", rows: rows, headings: false)
        #expect(drag.target == nil, "Far from the rows, there's nowhere to add")
        #expect(drag.drop() == nil)
        #expect(!drag.isLifted)
    }

    // MARK: Voice (`PhoneVoice`)

    @Test func voiceReadsATaskItsStepsAndANote() throws {
        let outline = try #require(SpokenOutline.read(
            "“Plan the Lisbon trip: book flights, find a place in Alfama, check my passport. And note that Manar wants a window seat.”"))
        #expect(outline.title == "Plan the Lisbon trip")
        #expect(outline.steps == ["Book flights", "Find a place in Alfama", "Check my passport"])
        #expect(outline.note == "Manar wants a window seat")
        #expect(SpokenOutline.read("pack: socks, shoes and a jacket")?.steps == ["Socks", "Shoes", "A jacket"])
        #expect(SpokenOutline.read("Call the bank tomorrow") == nil, "No steps and no note: the interpreter's")
        #expect(SpokenOutline.read("water the plants, note that the fern is thirsty")?.note == "The fern is thirsty")
    }

    @Test func voiceSaysWhatAddMakes() {
        #expect(SpokenOutline.addTitle(tasks: 1, steps: 3, notes: 1) == "Add task, 3 steps and note")
        #expect(SpokenOutline.addTitle(tasks: 1, steps: 1, notes: 0) == "Add task and 1 step")
        #expect(SpokenOutline.addTitle(tasks: 1, steps: 0, notes: 1) == "Add task and note")
        #expect(SpokenOutline.addTitle(tasks: 1, steps: 0, notes: 0) == "Add task")
        #expect(SpokenOutline.addTitle(tasks: 3, steps: 0, notes: 0) == "Add 3 tasks")
    }

    // MARK: Search (`PhoneSearch`)

    @Test func searchFindsTasksNotesAndDoneWithTheMatchInBold() throws {
        let phone = try TestPhone(seeded: true)
        let library = NextLibrary(lists: phone.store.allLists(includeArchived: false), sections: [], labels: [],
                                  tasks: [])
        let blocks = try phone.container.mainContext.fetch(FetchDescriptor<Block>())
        let all = SearchResults(blocks: blocks, query: "piranesi", filter: .all, library: library, now: phone.env.now,
                                calendar: TestClock.calendar)
        #expect(all.items.contains { $0.title == "Start Piranesi" && $0.kind == .open })
        #expect(SearchResults(blocks: blocks, query: "", filter: .all, library: library).items.isEmpty)
        let open = SearchResults(blocks: blocks, query: "piranesi", filter: .done, library: library)
        #expect(!open.items.contains { $0.kind == .open })
        let bold = SearchResults.bolded("Pair the Zigbee sensor", words: "zig")
        let runs = bold.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
        #expect(runs.count == 1)
        #expect(String(bold[runs.first!.range].characters) == "Zig")
    }
}
