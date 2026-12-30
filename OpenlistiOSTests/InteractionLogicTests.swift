//
//  InteractionLogicTests.swift
//  OpenlistiOSTests
//

import Foundation
import CoreGraphics
import SwiftData
import SwiftUI
import Testing
@testable import OpenlistiOS

/// The iPhone's interactions: finishing a task, the date
/// sheet's changes, selection, the dragged +, voice's outline, search and
/// capture's dates.
@MainActor
struct InteractionLogicTests {
    @Test func groupArrivalsAreBoundedAndReduceMotionRemovesTheDelay() {
        #expect(OLStyle.smooth.staggered(at: 1) == OLStyle.smooth.delay(0.045))
        #expect(OLStyle.smooth.staggered(at: 5) == OLStyle.smooth.delay(0.18))
        #expect(OLStyle.smooth.staggered(at: 100) == OLStyle.smooth.staggered(at: 4))
        #expect(OLStyle(reduceMotion: true).fading(OLStyle.smooth.staggered(at: 5)) == OLStyle.crossFade)
    }

    @Test func calendarZoomSharesOneHeaderAndStaysStillUnderReduceMotion() {
        for (start, small, full) in [(false, 1.24, 1.6), (true, 0.8, 0.5)] {
            #expect(OLZoomDepth.showsHours(at: OLZoomDepth.depth(for: small, fromHours: start)) == start)
            #expect(OLZoomDepth.showsHours(at: OLZoomDepth.depth(for: full, fromHours: start)) != start)
        }
        for depth in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let days = OLZoomDepth(hours: false, depth: depth, reduced: false)
            let hours = OLZoomDepth(hours: true, depth: depth, reduced: false)
            #expect(days.share + hours.share == 1)
            #expect(days.leads != hours.leads && hours.leads == (depth >= 0.5))
            #expect(days.scale >= 1 && hours.scale <= 1)
            for showsHours in [false, true] {
                let still = OLZoomDepth(hours: showsHours, depth: depth, reduced: true)
                #expect(still.scale == 1)
                #expect(still.share == (showsHours ? hours : days).share)
            }
        }
    }

    @Test func repeatedCalendarTurnsStayWithinOneStepAndCanReverse() {
        var forward = CalendarPageTurn(3)
        #expect(forward.remaining == 0)
        forward.animatableData = 0.4
        #expect(forward.remaining == 1)
        forward.animatableData = 2.75
        #expect(forward.remaining == 0.25)
        var back = CalendarPageTurn(2)
        back.animatableData = forward.animatableData
        #expect(back.remaining == -0.75)
        back.animatableData = 4
        #expect(back.remaining == -1)
    }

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

    @Test func aDateSwipeWaitsForReleaseAndStaysOnItsPage() async throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        let navigator = phone.env.navigator
        let scope = PhoneRoute.upcoming.screenIdentifier
        navigator.open(.upcoming)
        func swipe() -> Task<Void, Never> {
            PhoneTaskSwipe.openDateAfterSwipe(task.id, in: phone.env, scope: scope)
        }

        let active = swipe()
        #expect(navigator.dateSheet == nil, "The gesture has not returned yet")
        await active.value
        #expect(navigator.dateSheet?.ids == [task.id])
        navigator.dateSheet = nil

        let navigated = swipe()
        navigator.open(.taskDetail(task.id))
        await navigated.value
        #expect(navigator.dateSheet == nil)
        navigator.pop()

        let replaced = swipe()
        navigator.show(.upcoming)
        await replaced.value
        #expect(navigator.dateSheet == nil, "A new arrival can have the same route")

        let searching = swipe()
        navigator.openSearch()
        await searching.value
        #expect(navigator.dateSheet == nil)
        navigator.search = nil

        let selected = swipe()
        phone.env.selection.begin(in: scope, with: task.id)
        await selected.value
        #expect(navigator.dateSheet == nil)
        phone.env.selection.end()

        let finished = swipe()
        phone.env.actions.toggle(task)
        await finished.value
        #expect(navigator.dateSheet == nil)
    }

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

    /// A repeating task moved by the date sheet, a lift tile or the select
    /// bar asks how first (`PhoneRepeatMove`); Someday and Clear don't.
    @Test func aRepeatingTaskMovedToAnotherDayAsksFirst() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        let calendar = TestClock.calendar, now = phone.env.now
        phone.store.applyWhen(.today(now: now, calendar: calendar), to: task, now: now)
        phone.store.setRecurrence(.daily, for: task)
        let due = task.dueDate
        #expect(phone.env.actions.setWhen([task], to: .tomorrow(now: now, calendar: calendar), keepsTime: true))
        #expect(phone.env.actions.asksRepeatMove, "It asks before moving")
        #expect(task.dueDate == due)
        #expect(phone.env.tray.message == nil, "No “Moved to” until it's answered")
        // Tonight is today: no other day, so it moves at once.
        #expect(phone.env.actions.setWhen([task], to: .tonight(now: now, calendar: calendar)))
        #expect(task.isEvening)
        // From tomorrow, Tonight is another day: it asks.
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: now))
        phone.store.applyWhen(.day(tomorrow, calendar: calendar), to: task, now: now)
        let asked = phone.env.tray.message
        #expect(phone.env.actions.setWhen([task], to: .tonight(now: now, calendar: calendar)))
        #expect(!task.isEvening && phone.env.tray.message?.id == asked?.id)

        // Someday has no day to ask about.
        #expect(phone.env.actions.setWhen([task], to: .someday))
        #expect(task.isSomeday)
    }

    /// Several tasks, one repeating, move together without the question.
    @Test func movingSeveralTasksDoesntAsk() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        let other = try #require(phone.task("Fix the dripping bathroom tap"))
        let calendar = TestClock.calendar, now = phone.env.now
        phone.store.applyWhen(.today(now: now, calendar: calendar), to: task, now: now)
        phone.store.setRecurrence(.daily, for: task)
        #expect(phone.env.actions.setWhen([task, other], to: .tomorrow(now: now, calendar: calendar)))
        #expect(!phone.env.actions.asksRepeatMove)
        #expect(phone.env.tray.message?.text == "Moved to Tomorrow")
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

    // MARK: The select bar

    /// Complete all: several get one batch Undo in the tray; one keeps its
    /// row's countdown. Either way the selection ends.
    @Test func theSelectBarCompletesWithOneBatchUndo() throws {
        let phone = try TestPhone(seeded: true)
        let a = try #require(phone.task("Start Piranesi"))
        let b = try #require(phone.task("Fix the dripping bathroom tap"))
        phone.env.selection.begin(in: "screen.today", with: a.id)
        phone.env.selection.toggle(b.id)
        PhoneSelectBar.completeAll([a, b], env: phone.env)
        #expect(!phone.env.selection.isActive)
        #expect(phone.env.tray.message?.actionTitle == "Undo", "Several: one Undo for them all")
        phone.env.tray.performAction()
        phone.env.actions.settleAll()
        #expect(!a.isCompleted && !b.isCompleted)

        let one = try TestPhone(seeded: true)
        let task = try #require(one.task("Start Piranesi"))
        PhoneSelectBar.completeAll([task], env: one.env)
        #expect(one.env.tray.message == nil, "One: its row's countdown has the Undo")
        #expect(one.env.actions.isClosing(task.id))
    }

    @Test func theSelectBarDatesMovesAndTrashes() throws {
        let phone = try TestPhone(seeded: true)
        let a = try #require(phone.task("Start Piranesi"))
        let b = try #require(phone.task("Fix the dripping bathroom tap"))
        phone.env.selection.begin(in: "screen.today", with: a.id)
        PhoneSelectBar.changeDate([a, b], env: phone.env)
        #expect(phone.env.navigator.dateSheet?.ids == [a.id, b.id])
        #expect(phone.env.navigator.dateSheet?.fromSelection == true)
        phone.env.navigator.dateSheet = nil

        let kyoto = try #require(phone.list("Weekend in Kyoto"))
        PhoneSelectBar.move([a, b], to: kyoto, env: phone.env)
        #expect(a.listID == kyoto.id && b.listID == kyoto.id)
        #expect(!phone.env.selection.isActive)
        phone.env.tray.performAction()
        #expect(a.listID != kyoto.id, "Undo moves them back")

        phone.env.selection.begin(in: "screen.today", with: a.id)
        PhoneSelectBar.trash([a, b], env: phone.env)
        #expect(a.trashID != nil && b.trashID != nil)
        #expect(!phone.env.selection.isActive)
        phone.env.tray.performAction()
        #expect(a.trashID == nil && b.trashID == nil, "Undo takes them out of Trash")
    }

    // MARK: The dragged + (`PhoneMagicPlus`)

    @Test func theGapFollowsTheFingerWithoutJumping() {
        let drag = PhonePlusDrag()
        let ids = (0..<4).map { _ in UUID() }
        func move(_ y: CGFloat, shifts: [CGFloat] = [0, 0, 0, 0]) {
            let rows = ids.indices.map { index in
                (id: ids[index], frame: CGRect(x: 0, y: 100 + CGFloat(index) * 52 + shifts[index], width: 390, height: 52))
            }
            drag.move(to: CGPoint(x: 160, y: y), scope: "screen.today", rows: rows, headings: false)
        }
        drag.lift()
        move(90)
        #expect(drag.target == .gap(scope: "screen.today", before: ids[0], after: nil, heading: false))
        // Cross a row before the previous gap opens, then hold the
        // finger still as the new gap finishes opening.
        for shift in [0, 13, 26, 39, PhonePlusDrag.gap] {
            move(140, shifts: [0, shift, shift, shift])
            #expect(drag.target == .gap(scope: "screen.today", before: ids[1], after: ids[0], heading: false))
        }
        move(200, shifts: [0, 52, 52, 52])
        #expect(drag.target == .gap(scope: "screen.today", before: ids[2], after: ids[1], heading: false))
        move(340)
        #expect(drag.target == .gap(scope: "screen.today", before: nil, after: ids[3], heading: false))
        drag.settle(animated: false)
        // A later drag of the same rows takes their new positions.
        drag.lift()
        move(140, shifts: [40, 40, 40, 40])
        #expect(drag.target == .gap(scope: "screen.today", before: ids[0], after: nil, heading: false))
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

    @Test func theDockDoesNotDropOntoTasksBehindIt() {
        let drag = PhonePlusDrag()
        drag.home = CGRect(x: 310, y: 740, width: 60, height: 60)
        drag.lift()
        drag.inboxZone = CGRect(x: 20, y: 740, width: 175, height: 60)
        let rows = [(id: UUID(), frame: CGRect(x: 0, y: 730, width: 390, height: 52))]
        drag.move(to: CGPoint(x: 120, y: 762), scope: "screen.today", rows: rows, headings: false)
        #expect(drag.target == .inbox)
        drag.move(to: CGPoint(x: 340, y: 770), scope: "screen.today", rows: rows, headings: false)
        #expect(drag.drop(animated: false) == nil)
        drag.lift()
        drag.move(to: CGPoint(x: 120, y: 762), scope: "screen.today", rows: rows, headings: false)
        #expect(drag.target == nil, "The old Inbox frame expired when the drag ended")
    }

    @Test func aCancelledPlusReturnsInPlaceWithReducedMotion() {
        let drag = PhonePlusDrag()
        drag.home = CGRect(x: 310, y: 740, width: 60, height: 60)
        drag.lift()
        drag.move(to: CGPoint(x: 140, y: 60), scope: nil, rows: [], headings: false)
        #expect(drag.drop(animated: false) == nil)
        #expect(!drag.isLifted && !drag.isDragging && !drag.isReturning)

        drag.lift()
        let point = CGPoint(x: 185, y: 260)
        drag.move(to: point, scope: "screen.today", rows: [], headings: false)
        #expect(drag.location == point)
        #expect(drag.drop(animated: false) == .gap(scope: "screen.today", before: nil, after: nil, heading: false))
        #expect(!drag.isDragging && !drag.isReturning)
    }

    /// An empty list takes the + anywhere over its body: its first task, or
    /// on the left edge its first heading.
    @Test func anEmptyListTakesADrop() {
        let drag = PhonePlusDrag()
        drag.home = CGRect(x: 350, y: 880, width: 60, height: 60)
        drag.inboxZone = CGRect(x: 20, y: 880, width: 180, height: 60)
        drag.lift()
        drag.move(to: CGPoint(x: 200, y: 400), scope: "screen.list.x", rows: [], headings: true)
        #expect(drag.target == .gap(scope: "screen.list.x", before: nil, after: nil, heading: false))
        drag.move(to: CGPoint(x: 20, y: 400), scope: "screen.list.x", rows: [], headings: true)
        #expect(drag.target == .gap(scope: "screen.list.x", before: nil, after: nil, heading: true))
        drag.move(to: CGPoint(x: 200, y: 80), scope: "screen.list.x", rows: [], headings: true)
        #expect(drag.target == nil, "Not over the bar and title")
    }

    /// VoiceOver can do what dragging the + does: a task for the Inbox
    /// anywhere, a heading on a list's page.
    @Test func thePlusSaysWhatDraggingItDoes() {
        let inbox = UUID(), list = UUID()
        #expect(PhonePlusDrag.hint(on: .today) == "Drop between tasks")
        #expect(PhonePlusDrag.hint(on: .list(list)) == "Left edge for a heading")
        #expect(PhonePlusDrag.hint(on: .lists) == nil)
        let today = PhonePlusDrag.spokenActions(on: .today, inboxListID: inbox)
        #expect(today.map(\.name) == ["Add to Inbox"])
        #expect(today.first?.request.listID == inbox)
        let page = PhonePlusDrag.spokenActions(on: .list(list), inboxListID: inbox)
        #expect(page.map(\.name) == ["Add to Inbox", "New heading"])
        #expect(page.last?.request.listID == list && page.last?.request.makesHeading == true)
    }

    // MARK: Capture

    /// A task let go between rows goes between them: after the row above,
    /// or above the first.
    @Test func captureAddsWhereThePlusWasLetGo() throws {
        let phone = try TestPhone(seeded: true)
        let kyoto = try #require(phone.list("Weekend in Kyoto"))
        let top = phone.store.children(of: nil, listID: kyoto.id)
        #expect(top.count >= 2)
        let added = try phone.store.saveCapture(.init(title: "Buy yen"), destinationID: kyoto.id)
        #expect(CaptureScreen.place(added, after: top[0].id, before: nil, in: phone.store))
        var order = phone.store.children(of: nil, listID: kyoto.id).map(\.id)
        #expect(order.firstIndex(of: added.id) == 1, "Right after the first row")

        let first = try phone.store.saveCapture(.init(title: "Check the forecast"), destinationID: kyoto.id)
        #expect(CaptureScreen.place(first, after: nil, before: top[0].id, in: phone.store))
        order = phone.store.children(of: nil, listID: kyoto.id).map(\.id)
        #expect(order.first == first.id, "Above the first")

        let elsewhere = try phone.store.saveCapture(.init(title: "Elsewhere"), destinationID: nil)
        #expect(!CaptureScreen.place(elsewhere, after: top[0].id, before: nil, in: phone.store),
                "A row in another list isn't a place for it")
    }

    /// A heading made from the + comes with Undo, which takes it out.
    @Test func aHeadingFromThePlusCanBeUndone() throws {
        let phone = try TestPhone(seeded: true)
        let kyoto = try #require(phone.list("Weekend in Kyoto"))
        let heading = phone.store.appendBlock(kind: .heading2, text: "Food", to: DocumentContext(listID: kyoto.id))
        phone.env.actions.reportHeading(heading)
        #expect(phone.env.tray.message?.text == "Added heading “Food”")
        phone.env.tray.performAction()
        #expect(phone.store.block(id: heading.id) == nil)
    }

    /// The date sheet's typed box in Capture: "next week 9am" is that day
    /// at nine.
    @Test func captureReadsATypedDate() throws {
        let calendar = TestClock.calendar, now = TestClock.mockupNow
        let when = try #require(DateParser.parseWhen("next week 9am", reference: now, calendar: calendar))
        let due = CaptureDueDate(when, calendar: calendar)
        let snapshot = due.snapshot(CaptureParse("Book a haircut", reference: now), defaultDay: nil, calendar: calendar)
        #expect(snapshot.includesTime)
        #expect(snapshot.date.map { calendar.component(.hour, from: $0) } == 9)
    }

    // MARK: Voice (`PhoneVoice`)

    @Test func voiceReadsATaskItsStepsAndANote() throws {
        let outline = try #require(SpokenOutline.read(
            "“Plan the Vienna trip: book flights, find a place in Neubau, check my passport. And note that Robin wants a window seat.”"))
        #expect(outline.title == "Plan the Vienna trip")
        #expect(outline.steps == ["Book flights", "Find a place in Neubau", "Check my passport"])
        #expect(outline.note == "Robin wants a window seat")
        #expect(SpokenOutline.read("pack: socks, shoes and a jacket")?.steps == ["Socks", "Shoes", "A jacket"])
        #expect(SpokenOutline.read("Call the bank tomorrow") == nil, "No steps and no note: the interpreter's")
        #expect(SpokenOutline.read("water the plants, note that the fern is thirsty")?.note == "The fern is thirsty")
        #expect(SpokenOutline.read("Call the plumber at 5:30 PM tomorrow") == nil, "A time's colon starts no steps")
        #expect(SpokenOutline.read("Call the dentist tomorrow at 9:30. Buy milk.") == nil)
        #expect(SpokenOutline.read("Pack by 5:30: socks, shoes")?.steps == ["Socks", "Shoes"])
    }

    @Test func voiceSaysWhatAddMakes() {
        #expect(SpokenOutline.addTitle(tasks: 1, steps: 3, notes: 1) == "Add task, 3 steps and note")
        #expect(SpokenOutline.addTitle(tasks: 1, steps: 1, notes: 0) == "Add task and 1 step")
        #expect(SpokenOutline.addTitle(tasks: 1, steps: 0, notes: 1) == "Add task and note")
        #expect(SpokenOutline.addTitle(tasks: 1, steps: 0, notes: 0) == "Add task")
        #expect(SpokenOutline.addTitle(tasks: 3, steps: 0, notes: 0) == "Add 3 tasks")
    }

    /// The interpreter split what was said into three tasks; the page had
    /// shown one task with steps and a note. Add saves what was shown, with
    /// a step taken out and the list picked, and Undo takes it all back.
    @Test func voiceSavesTheOutlineAsPreviewedWhenTheInterpreterSplitsIt() throws {
        let phone = try TestPhone(seeded: true)
        let said = "Plan the Vienna trip: book flights, find a place in Neubau, check my passport. And note that Robin wants a window seat."
        let heard = ["Plan the Vienna trip", "Book flights", "Find a place in Neubau"].flatMap {
            SpokenCapture.fallback($0, vocabulary: .init(), reference: phone.env.now)
        }
        #expect(heard.count == 3)
        let reading = try #require(phone.list("Reading"))
        var preview = VoicePreview()
        preview.removedSteps.insert(.init(position: 2, title: "Check my passport"))
        preview.pickedLists[VoicePreview.outlineID] = reading.id
        let cards = preview.cards(transcript: said, heard: heard, lists: [])
        #expect(cards.count == 1, "One task, as previewed")
        #expect(cards.first?.steps.map(\.title) == ["Book flights", "Find a place in Neubau"])
        #expect(cards.first?.note == "Robin wants a window seat")
        #expect(cards.first?.listID == reading.id)
        #expect(VoicePreview.addTitle(cards) == "Add task, 2 steps and note")

        let saved = VoicePreview.save(cards, into: phone.store, destinationID: nil, undatedDay: nil,
                                      someday: true, labels: ["travel"])
        #expect(saved.error == nil)
        #expect(saved.tasks.count == 1 && saved.steps == 2)
        let task = try #require(saved.tasks.first)
        #expect(task.displayTitle == "Plan the Vienna trip")
        #expect(task.isSomeday && task.dueDate == nil)
        let travel = try #require(task.labelIDs.first)
        #expect(task.labelIDs.count == 1 && phone.store.label(id: travel)?.name == "travel")
        #expect(task.listID == reading.id)
        #expect(task.note == "Robin wants a window seat")
        #expect(phone.task("Book flights")?.parentID == task.id)
        #expect(phone.task("Check my passport") == nil, "A step taken out isn't added")

        phone.env.actions.reportCapture(saved.made, text: "Added a task and 2 steps to Reading")
        phone.env.tray.performAction()
        #expect(phone.task("Plan the Vienna trip") == nil, "Undo takes the task back")
        #expect(phone.task("Book flights") == nil, "and its steps")
    }

    /// The note taken out, or the task: what's left is what's added.
    @Test func voiceRemovalsAndSeveralTasks() throws {
        let phone = try TestPhone(seeded: true)
        let said = "Plan the Vienna trip: book flights. And note that Robin wants a window seat."
        let heard = SpokenCapture.fallback("Plan the Vienna trip", vocabulary: .init(), reference: phone.env.now)
        var preview = VoicePreview()
        preview.removedNote = true
        #expect(preview.cards(transcript: said, heard: heard, lists: []).first?.note == nil)
        preview.removedTasks.insert(try #require(heard.first).id)
        #expect(preview.cards(transcript: said, heard: heard, lists: []).isEmpty)

        // No outline in the words: each task heard, a list picked on one.
        let two = ["Call the bank", "Water the plants"].flatMap {
            SpokenCapture.fallback($0, vocabulary: .init(), reference: phone.env.now)
        }
        var several = VoicePreview()
        let reading = try #require(phone.list("Reading"))
        several.pickedLists[try #require(two.last).id.uuidString] = reading.id
        let cards = several.cards(transcript: "Call the bank. Water the plants.", heard: two, lists: [])
        #expect(cards.map(\.title) == ["Call the bank", "Water the plants"])
        #expect(cards.map(\.listID) == [nil, reading.id])

        // The first was saved and the second couldn't be: only that one is left to try.
        several.addingFailed(saved: [try #require(two.first).id])
        #expect(several.cards(transcript: "Call the bank. Water the plants.", heard: two, lists: []).map(\.title) == ["Water the plants"])
    }

    /// Add adds once: a second press, or the reading finishing after it,
    /// adds nothing more; listening again starts over.
    @Test func voiceAddsOnce() {
        var preview = VoicePreview()
        preview.addsWhenRead = true
        let first = preview.beginAdding()
        let second = preview.beginAdding()
        #expect(first)
        #expect(!second, "A double tap adds once")
        preview.addingFailed(saved: [])
        let retry = preview.beginAdding()
        #expect(retry, "A failed save can be tried again")
        preview.restart()
        #expect(!preview.hasAdded && !preview.addsWhenRead, "Listening again forgets an Add pressed before")
    }

    // MARK: Search (`PhoneSearch`)

    /// Notes: a list's text, found under Notes only, opening its list (the
    /// Inbox's own route for the Inbox); a task opens its page.
    @Test func searchsNotesFilterAndWhereResultsOpen() throws {
        let phone = try TestPhone(seeded: true)
        let reading = try #require(phone.list("Reading"))
        _ = phone.store.appendBlock(kind: .paragraph, text: "Anything by Le Guin next.", to: DocumentContext(listID: reading.id))
        let inbox = try #require(phone.store.inboxList())
        _ = phone.store.appendBlock(kind: .paragraph, text: "Le Guin's essays, maybe.", to: DocumentContext(listID: inbox.id))
        let library = NextLibrary(lists: phone.store.allLists(includeArchived: false), sections: [], labels: [], tasks: [])
        let blocks = try phone.container.mainContext.fetch(FetchDescriptor<Block>())
        let notes = SearchResults(blocks: blocks, query: "le guin", filter: .notes, library: library)
        #expect(notes.items.count == 2 && notes.items.allSatisfy { $0.kind == .note })
        #expect(notes.items.contains { $0.meta == "Note in Reading" })
        #expect(SearchResults(blocks: blocks, query: "le guin", filter: .open, library: library).items.isEmpty)
        let routes = notes.items.compactMap { SearchResults.route(for: $0, inboxListID: inbox.id) }
        #expect(Set(routes.map(\.screenIdentifier)) == Set([PhoneRoute.list(reading.id).screenIdentifier,
                                                              PhoneRoute.inbox.screenIdentifier]))
        let task = try #require(SearchResults(blocks: blocks, query: "piranesi", filter: .open, library: library).items.first)
        #expect(SearchResults.route(for: task, inboxListID: inbox.id) == .taskDetail(task.block.id))
        let ryokan = SearchResults(blocks: blocks, query: "Book the ryokan", filter: .open, library: library,
                                   now: phone.env.now, calendar: TestClock.calendar)
        let match = try #require(ryokan.items.first)
        #expect(match.spokenMetadata == "Due Mon · Weekend in Kyoto · Tomorrow")
        #expect(match.metadata.map { String($0.characters) } == match.spokenMetadata)
    }

    @Test func searchFindsTasksNotesAndDoneWithTheMatchInBold() throws {
        let phone = try TestPhone(seeded: true)
        let library = NextLibrary(lists: phone.store.allLists(includeArchived: false), sections: [], labels: [],
                                  tasks: [])
        let blocks = try phone.container.mainContext.fetch(FetchDescriptor<Block>())
        let all = SearchResults(blocks: blocks, query: "piranesi", filter: .all, library: library, now: phone.env.now,
                                calendar: TestClock.calendar)
        #expect(all.items.contains { $0.title == "Start Piranesi" && $0.kind == .open })
        let open = SearchResults(blocks: blocks, query: "piranesi", filter: .done, library: library)
        #expect(!open.items.contains { $0.kind == .open })
        let bold = SearchResults.bolded("Pair the motion sensor", words: "mot")
        let runs = bold.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
        #expect(runs.count == 1)
        #expect(String(bold[runs.first!.range].characters) == "mot")
    }
}
