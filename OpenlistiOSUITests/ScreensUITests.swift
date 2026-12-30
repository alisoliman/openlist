//
//  ScreensUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// Each screen of the iPhone mockups, walked through what it does: ticking
/// with Undo, Working's controls, Capture, triage, Select, Task detail, Find,
/// Activity, Settings and Trash. With `OPENLIST_SHOTS_DIR` in the runner's
/// environment (`TEST_RUNNER_OPENLIST_SHOTS_DIR` through xcodebuild), each
/// step's screen is saved there for review against the mockups.
final class ScreensUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Today

    /// A tick dwells on its row with its countdown (`PhoneComplete`), and no
    /// toast repeats the Undo; tapping the countdown takes it back.
    @MainActor
    func testTodayTickAndUndo() {
        let app = XCUIApplication.reviewSession()
        // The row's Undo has its own timer, independent of review trays.
        app.launchArguments += ["-settings.undoDwellSeconds", "8"]
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        let tick = app.buttons["Complete Fix the dripping bathroom tap"]
        XCTAssertTrue(tick.waitForExistence(timeout: 5))
        // The third late row starts under the dock, below the ring and Up
        // next, where a tap lands on the dock; the dock doesn't stop
        // XCUITest calling it hittable, so it's brought above the dock's top.
        revealTodayControl(tick, in: app)
        app.withoutAnimationWait {
            tick.tap()
            let undo = app.buttons["Undo completing Fix the dripping bathroom tap"]
            XCTAssertTrue(undo.waitForExistence(timeout: 5), "The row's countdown offers Undo")
            XCTAssertFalse(app.screen("tray").exists, "No second Undo in a toast")
            snap(app, "today-dwell")
            undo.tap()
        }
        XCTAssertTrue(app.buttons["Complete Fix the dripping bathroom tap"].waitForExistence(timeout: 5))
    }

    /// Everything done leaves Today clear, and Calendar still shows what's
    /// to come.
    @MainActor
    func testTodayClears() {
        let app = launch(environment: ["OpenlistOpenRoute": "working"])
        app.waitForScreen("screen.working", timeout: 20)
        app.finishTodayFromFocus()
        snap(app, "today-clear")
        app.dock("calendar").tap()
        app.waitForScreen("screen.calendar")
        XCTAssertTrue(app.buttons["Prep board update slides"].waitForExistence(timeout: 5), "Friday's task is still to come")
    }

    /// Today has no days to browse; Calendar's hours do, and Today stays
    /// today.
    @MainActor
    func testTimelineBrowsesDaysAndTodayStaysToday() {
        let app = launch()
        let today = app.screen("screen.today")
        let wednesday = XCUIApplication.fixtureDay(23) + ", Today"
        let friday = XCUIApplication.fixtureDay(25)
        XCTAssertFalse(today.buttons[wednesday].exists)

        let timeline = app.openHours()
        // Today's own day says so after its date, as VoiceOver hears it.
        XCTAssertTrue(timeline.buttons[wednesday].isSelected)
        timeline.buttons[friday].tap()
        XCTAssertTrue(timeline.buttons[friday].isSelected)
        snap(app, "timeline-nearby-day")
        timeline.buttons["timeline.days"].tap()
        app.waitForScreen("screen.calendar")

        app.dock("today").tap()
        app.waitForScreen("screen.today")
        XCTAssertTrue(today.buttons["Order new water filters"].waitForExistence(timeout: 5))
        XCTAssertFalse(today.buttons["Prep board update slides"].exists)

        app.openHours()
        XCTAssertTrue(timeline.buttons[wednesday].isSelected, "From Calendar's today, the hours open on today")
    }

    @MainActor
    func testMovingTheMorningCardLeavesOneUndoAndSettlesToday() {
        let app = launch(environment: ["OpenlistMorning": "1"])
        let move = app.buttons["morning.moveAll"]
        XCTAssertTrue(move.wait(for: \.isHittable, toEqual: true, timeout: 10))
        move.tap()
        let tray = app.screen("tray")
        XCTAssertTrue(tray.staticTexts["Moved 3 tasks to today"].waitForExistence(timeout: 5))
        XCTAssertTrue(move.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "tray.action").count, 1)
        app.buttons["tray.action"].tap()
        XCTAssertTrue(tray.waitForNonExistence(timeout: 5))
        app.dock("inbox").tap()
        app.waitForScreen("screen.inbox")
        app.dock("today").tap()
        app.waitForScreen("screen.today")
        XCTAssertFalse(move.exists)
    }

    @MainActor
    func testTodayCompletedTasksExpandInline() {
        let app = launch()
        let today = app.screen("screen.today")
        let fold = today.buttons["today.done"]
        let standup = today.buttons["Standup notes"]
        let reply = today.buttons["Reply to Kasuga about the tatami room"]
        revealTodayControl(fold, in: app)
        XCTAssertEqual(fold.value as? String, "Collapsed")
        XCTAssertFalse(standup.exists)
        XCTAssertFalse(reply.exists)

        fold.tap()
        XCTAssertEqual(fold.value as? String, "Expanded")
        revealTodayControl(standup, in: app)
        revealTodayControl(reply, in: app)
        XCTAssertFalse(app.screen("screen.activity").exists)
        snap(app, "today-completed-expanded")

        revealTodayControl(fold, in: app)
        fold.tap()
        XCTAssertEqual(fold.value as? String, "Collapsed")
        XCTAssertTrue(standup.waitForNonExistence(timeout: 5))
        XCTAssertFalse(reply.exists)
    }

    // MARK: Timeline

    @MainActor
    func testCalendarWeekAndDayKeepSelectionAndNewTaskDate() {
        let app = launch()
        app.dock("calendar").tap()
        app.waitForScreen("screen.calendar")
        let today = app.buttons["calendar.date.0"]
        XCTAssertTrue(today.wait(for: \.isSelected, toEqual: true, timeout: 5))
        snap(app, "calendar-agenda")
        app.buttons["calendar.nextWeek"].tap()
        let next = app.buttons["calendar.date.7"]
        XCTAssertTrue(next.wait(for: \.isSelected, toEqual: true, timeout: 5))
        snap(app, "calendar-next-week")
        app.buttons["calendar.previousWeek"].tap()
        XCTAssertTrue(today.wait(for: \.isSelected, toEqual: true, timeout: 5))
        app.buttons["calendar.date.2"].tap()
        app.waitForScreen("screen.timeline")
        XCTAssertTrue(app.buttons["calendar.date.2"].isSelected)
        app.buttons["timeline.days"].tap()
        app.waitForScreen("screen.calendar")
        XCTAssertTrue(app.buttons["calendar.date.2"].isSelected)
        app.pageBarButton("calendar.new").tap()
        let capture = app.waitForScreen("screen.capture")
        XCTAssertEqual(capture.buttons["capture.dueDate"].value as? String, "Fri 25")
        app.swipeCaptureDown()
        app.waitForScreenToClose("screen.capture")
        app.buttons["calendar.dayView"].tap()
        app.waitForScreen("screen.timeline")
        XCTAssertTrue(app.buttons["calendar.date.2"].isSelected)
        app.buttons["timeline.returnToToday"].tap()
        XCTAssertTrue(today.wait(for: \.isSelected, toEqual: true, timeout: 5))
        snap(app, "calendar-hours")
    }

    @MainActor
    func testCalendarAgendaOffersMeetingDetailsAndTaskCompletion() {
        let app = launch()
        app.dock("calendar").tap()
        app.waitForScreen("screen.calendar")
        let event = app.element(beginningWith: "Design sync, meeting, 14:00 to 15:00")
        XCTAssertTrue(event.wait(for: \.isHittable, toEqual: true, timeout: 5))
        event.tap()
        let open = app.buttons["Open in Calendar"]
        XCTAssertTrue(open.wait(for: \.isHittable, toEqual: true, timeout: 5))
        snap(app, "calendar-meeting")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.15)).tap()
        XCTAssertTrue(open.waitForNonExistence(timeout: 5))
        let task = "Write interview feedback for Priya"
        let check = app.buttons["Complete \(task)"]
        XCTAssertTrue(check.wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.withoutAnimationWait {
            check.tap()
            let undo = app.buttons["Undo completing \(task)"]
            XCTAssertTrue(undo.waitForExistence(timeout: 5))
            undo.tap()
        }
        XCTAssertTrue(check.waitForExistence(timeout: 5))
    }

    @MainActor
    func testCalendarAllDayAndPrivateEvents() {
        let app = launch(environment: ["OpenlistReviewMeetings": "crowded"])
        app.dock("calendar").tap()
        app.waitForScreen("screen.calendar")
        let busy = app.element(beginningWith: "Busy, meeting, 12:00 to 13:00")
        let allDay = app.element(beginningWith: "Team day, all day")
        let privateDetails = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Private ")).firstMatch
        XCTAssertTrue(allDay.waitForExistence(timeout: 5))
        XCTAssertTrue(busy.waitForExistence(timeout: 5))
        XCTAssertFalse(privateDetails.exists)
        snap(app, "calendar-busy-agenda")
        app.buttons["calendar.date.0"].tap()
        app.waitForScreen("screen.timeline")
        XCTAssertTrue(allDay.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(busy.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(privateDetails.exists)
        let more = app.buttons["timeline.overlap"]
        XCTAssertTrue(more.wait(for: \.isHittable, toEqual: true, timeout: 5))
        snap(app, "calendar-busy-day")
        more.tap()
        let call = app.element(beginningWith: "Call home, meeting, 12:25 to 12:35")
        XCTAssertTrue(call.wait(for: \.isHittable, toEqual: true, timeout: 5))
        snap(app, "calendar-overlap")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.15)).tap()
        XCTAssertTrue(call.waitForNonExistence(timeout: 5))
        busy.tap()
        XCTAssertTrue(app.buttons["Open in Calendar"].waitForExistence(timeout: 5))
        XCTAssertFalse(privateDetails.exists)
        snap(app, "calendar-busy-details")
    }

    @MainActor
    func testCalendarPinchAndTapBothLeaveTheDestinationUsable() {
        let app = launch()
        app.dock("calendar").tap()
        app.waitForScreen("screen.calendar")
        let today = app.buttons["calendar.day.0"]
        // XCTest chooses the finger locations and approximates the scale.
        // Exact release thresholds are covered in InteractionLogicTests.
        app.screen("screen.calendar").pinch(withScale: 1.6, velocity: 1.2)
        app.waitForScreen("screen.timeline")
        XCTAssertTrue(app.buttons["timeline.days"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        // The timeline runs under the dock. The second finger can fall
        // on the +, but this is one pinch, never a request to add a task.
        app.screen("timeline.card").pinch(withScale: 0.5, velocity: -1.2)
        XCTAssertFalse(app.screen("screen.capture").exists)
        app.waitForScreen("screen.calendar")
        XCTAssertTrue(today.wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.withoutAnimationWait {
            let start = Date()
            today.tap()
            frames("calendar-day", since: start, for: 0.9)
        }
        app.waitForScreen("screen.timeline")
        app.buttons["timeline.days"].tap()
        XCTAssertTrue(today.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor
    func testTimelineDaysAndPlanning() {
        let app = launch()
        app.openHours()
        XCTAssertTrue(app.element(beginningWith: "Draft Q3 OKRs, Now ·").exists)
        XCTAssertTrue(app.element(beginningWith: "Design sync, meeting, 14:00 to 15:00").exists)
        snap(app, "timeline")
        app.buttons["timeline.toPlan"].tap()
        XCTAssertTrue(app.screen("tray").waitForExistence(timeout: 5))
        snap(app, "timeline-planned")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Friday'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["calendar.date.2"].wait(for: \.isSelected, toEqual: true, timeout: 5))
        let today = app.buttons["timeline.returnToToday"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        today.tap()
        XCTAssertTrue(today.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.element(beginningWith: "Draft Q3 OKRs, Now ·").waitForExistence(timeout: 5))
        app.buttons["timeline.days"].tap()
        app.waitForScreen("screen.calendar")
    }

    /// A task to plan, held and dropped on the timeline, lands at the time
    /// under the finger; a planned block moves the same way.
    @MainActor
    func testTimelineDragToPlan() {
        let app = launch()
        app.openHours()
        let card = app.descendants(matching: .any)["timeline.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        snap(app, "timeline-day")
        // The card runs on under the dock, where its hours fade: the hours in
        // sight end 56 pt above the dock's bar (its tabs sit 6 pt inside it).
        let inSight = min(card.frame.maxY, app.dock("today").frame.minY - 62) - card.frame.minY
        let onCard = { (fraction: CGFloat) in
            card.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0)).withOffset(CGVector(dx: 0, dy: inSight * fraction))
        }
        // The row's first chip, the most late task, in view at the row's start.
        let chip = app.buttons.matching(identifier: "plan.chip").firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        let title = chip.label.components(separatedBy: ", ").dropLast().joined(separator: ", ")
        XCTAssertEqual(title, "Close out Q2 retro actions")
        chip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 1.2, thenDragTo: onCard(0.75), withVelocity: .slow, thenHoldForDuration: 1.0)
        XCTAssertTrue(app.screen("tray").staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Planned “\(title)” · Today"))
            .firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(identifier: "plan.chip").matching(NSPredicate(format: "label BEGINSWITH %@", title))
            .firstMatch.exists, "A planned task leaves the row")
        snap(app, "timeline-dropped")
        // The message sits over the card's last hours, where the next drop goes.
        app.dismissTray()
        let block = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Write interview feedback for Priya, 11:30'")).firstMatch
        XCTAssertTrue(block.exists)
        block.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 1.2, thenDragTo: onCard(0.95), withVelocity: .slow, thenHoldForDuration: 1.0)
        XCTAssertTrue(app.screen("tray").staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH 'Planned “Write interview feedback for Priya” · Today'"))
            .firstMatch.waitForExistence(timeout: 5))
    }

    // MARK: Working

    @MainActor
    func testFocusTicksTheStepThenTheTask() {
        let app = launch(environment: ["OpenlistOpenRoute": "task:Write interview feedback for Priya"])
        app.waitForScreen("screen.taskDetail", timeout: 45)
        app.buttons["detail.more"].tap()
        // The system menu exposes the title alone. The inline row
        // behind it has the same label and its own identifier.
        let menuItem = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@",
                                                       "Add a step", "detail.addSubtaskStart")).firstMatch
        XCTAssertTrue(menuItem.waitForExistence(timeout: 5))
        menuItem.tap()
        let field = app.textFields["detail.addSubtask"]
        XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.type("Collect interview notes\n", into: field)
        XCTAssertTrue(app.buttons["Collect interview notes"].waitForExistence(timeout: 5))
        app.type("\n", into: field)
        let start = app.buttons["detail.start"]
        XCTAssertTrue(start.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let origin = start.frame
        start.tap()
        app.waitForScreen("screen.working")
        let step = app.buttons["focus.step"]
        XCTAssertTrue(step.waitForExistence(timeout: 5))
        XCTAssertTrue(step.label.contains("Collect interview notes"))
        step.tap()
        let done = app.buttons["working.done"]
        XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(done.label.contains("Write interview feedback for Priya"))
        let actions = app.buttons.matching(identifier: "tray.action")
        XCTAssertEqual(actions.count, 1, "Only the tray on Focus has an action")
        let stepUndo = actions.firstMatch
        XCTAssertTrue(stepUndo.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
        stepUndo.tap()
        XCTAssertTrue(step.wait(for: \.isHittable, toEqual: true, timeout: 5))
        step.tap()
        XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
        done.tap()
        app.waitForScreenToClose("screen.working")
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(actions.firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
        XCTAssertEqual(actions.count, 1, "Only the task's page keeps Undo after the zoom")
        let undo = app.buttons["detail.reopen"]
        XCTAssertTrue(undo.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(undo.frame.midX, origin.midX, accuracy: 1)
        XCTAssertEqual(undo.frame.midY, origin.midY, accuracy: 1)
        undo.tap()
        XCTAssertTrue(start.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    /// Pause shows its glyph alone; Paused and Resume follow.
    @MainActor
    func testWorkingPauseAndResume() {
        let app = launch()
        app.buttons["today.upNext.play"].tap()
        app.waitForScreen("screen.working")
        let pause = app.buttons["working.pause"]
        XCTAssertEqual(pause.label, "Pause")
        // The ring's time, as one element VoiceOver and the tests reach.
        let timer = app.descendants(matching: .any)["focus.timer"]
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        XCTAssertEqual(timer.label, "Focus")
        // Focus's pomodoro: 40 minutes recorded at launch is round 2 of 4.
        XCTAssertEqual(app.descendants(matching: .any)["focus.rounds"].label, "Focus · round 2 of 4")
        pause.tap()
        let paused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Resume'"), object: pause)
        XCTAssertEqual(XCTWaiter().wait(for: [paused], timeout: 5), .completed)
        XCTAssertEqual(app.descendants(matching: .any)["focus.rounds"].label, "Paused · round 2 of 4")
        snap(app, "working-paused")
        app.buttons["working.pause"].tap()
        let running = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Pause'"), object: pause)
        XCTAssertEqual(XCTWaiter().wait(for: [running], timeout: 5), .completed)
        // Skip to break: the round's break, which the Live Activity reads too.
        app.buttons["focus.skip"].tap()
        let resting = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Break · then round 2 of 4'"),
                                                object: app.descendants(matching: .any)["focus.rounds"])
        XCTAssertEqual(XCTWaiter().wait(for: [resting], timeout: 5), .completed)
        app.buttons["working.close"].tap()
        app.waitForScreenToClose("screen.working")
    }

    // MARK: Capture and Inbox

    @MainActor
    func testQuickAddUsesTheTimelinesDayUnlessTheTitleNamesAnotherDay() {
        let app = launch()
        let timeline = app.openHours()
        let friday = timeline.buttons[XCUIApplication.fixtureDay(25)]
        friday.tap()
        app.dock("capture").tap()
        let capture = app.waitForScreen("screen.capture")
        let due = capture.buttons["capture.dueDate"]
        let field = capture.textViews["capture.field"]
        XCTAssertEqual(due.value as? String, "Fri 25")

        let fridayTitle = "Review the travel budget"
        app.type("\(fridayTitle)\n", into: field)
        XCTAssertTrue(app.screen("capture.added").waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Fri 25", "Return keeps the selected day's default for the next task")

        let thursdayTitle = "Send booking confirmation"
        app.type("\(thursdayTitle) tomorrow", into: field)
        XCTAssertEqual(due.value as? String, "Tomorrow")
        capture.buttons["capture.add"].tap()
        app.waitForScreenToClose("screen.capture")

        XCTAssertTrue(friday.isSelected)
        let chips = app.buttons.matching(identifier: "plan.chip")
        XCTAssertTrue(chips.matching(NSPredicate(format: "label BEGINSWITH %@", fridayTitle)).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(chips.matching(NSPredicate(format: "label BEGINSWITH %@", thursdayTitle)).firstMatch.exists)

        timeline.buttons[XCUIApplication.fixtureDay(24)].tap()
        XCTAssertTrue(chips.matching(NSPredicate(format: "label BEGINSWITH %@", thursdayTitle)).firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testCaptureTypesTokensAndAdds() throws {
        let app = launch()
        app.dock("capture").tap()
        app.waitForScreen("screen.capture")
        let field = app.textViews["capture.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.type("Buy yen for the trip fri 6pm ~15m #travel", into: field)
        // The line it understood (`PhoneCapture`).
        XCTAssertTrue(app.element(beginningWith: "Saves as Friday 25 September, 18:00").waitForExistence(timeout: 5))
        snap(app, "capture")
        // Return adds and clears the field for the next task; Done closes.
        app.type("\n", into: field)
        let added = app.screen("capture.added")
        XCTAssertTrue(added.waitForExistence(timeout: 5))
        XCTAssertTrue(added.label.contains("Added “Buy yen for the trip” to Inbox"))
        // Empty for the next task; VoiceOver still names the field "New task".
        XCTAssertEqual(field.value as? String, "")
        XCTAssertEqual(field.label, "New task")
        XCTAssertEqual(app.buttons["capture.add"].label, "Done")
        app.buttons["capture.add"].tap()
        app.waitForScreenToClose("screen.capture")
        app.openInbox()
        XCTAssertEqual(app.buttons["inbox.triage"].label, "File 7 tasks")
        XCTAssertTrue(app.buttons["Buy yen for the trip"].exists)
    }

    /// A date is optional; the date sheet's tiles and its typed box, in
    /// the sheet, set what Add saves.
    @MainActor
    func testCapturePicksDueDateAndAdds() {
        let app = launch(environment: ["OpenlistOpenRoute": "inbox"])
        app.waitForScreen("screen.inbox", timeout: 20)
        app.dock("capture").tap()
        app.waitForScreen("screen.capture")
        let due = app.buttons["capture.dueDate"]
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "None")
        XCTAssertFalse(due.isSelected, "In the Inbox, no day to show")
        app.type("Book a haircut", into: app.textViews["capture.field"])
        due.tap()
        for tile in ["today", "tonight", "tomorrow", "someday"] {
            XCTAssertTrue(app.buttons["dateSheet.\(tile)"].waitForExistence(timeout: 5))
        }
        snap(app, "capture-date-panel")
        let typed = app.textFields["dateSheet.field"]
        let fieldWasVisible = typed.isHittable
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Tomorrow")
        XCTAssertTrue(due.isSelected, "Lit with a day to show")
        // "none" typed in the panel takes the picked day back off.
        due.tap()
        XCTAssertTrue(typed.waitForExistence(timeout: 5))
        if fieldWasVisible {
            XCTAssertTrue(typed.wait(for: \.isHittable, toEqual: true, timeout: 5),
                          "Reopening the picker restores its height even while the draft's keyboard closes")
        }
        snap(app, "capture-date-reopened")
        typed.tap()
        typed.typeText("none\n")
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "None")
        XCTAssertFalse(due.isSelected, "Not lit once the day is cleared")
        // An evening keeps its own time.
        due.tap()
        XCTAssertTrue(typed.waitForExistence(timeout: 5))
        typed.tap()
        typed.typeText("tonight 8pm\n")
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Tonight · 20:00")
        due.tap()
        XCTAssertTrue(typed.waitForExistence(timeout: 5))
        typed.tap()
        typed.typeText("next week 9am\n")
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Mon 28, 09:00")
        app.buttons["capture.add"].tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.buttons["Book a haircut"].waitForExistence(timeout: 5))
        app.buttons["Book a haircut"].tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(app.buttons["detail.when"].label.contains("Mon 28 · 09:00"))
    }

    /// Picking a day overrides date words but keeps the original draft;
    /// going back from the date panel keeps the draft, which Return then saves.
    @MainActor
    func testCaptureDuePickerCancelAndReturnPreserveDraft() {
        let app = launch(environment: ["OpenlistOpenRoute": "inbox"])
        app.waitForScreen("screen.inbox", timeout: 20)
        app.dock("capture").tap()
        app.waitForScreen("screen.capture")
        let field = app.textViews["capture.field"]
        app.type("Book studio fri 6pm ~30m #travel", into: field)
        let due = app.buttons["capture.dueDate"]
        XCTAssertEqual(due.value as? String, "Fri 25, 18:00")
        due.tap()
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Tomorrow, 18:00", "A tile keeps a timed task's time")
        XCTAssertEqual(field.value as? String, "Book studio fri 6pm ~30m #travel")
        due.tap()
        let back = app.buttons["Back to the task"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Tomorrow, 18:00")
        XCTAssertEqual(field.value as? String, "Book studio fri 6pm ~30m #travel")
        field.tap()
        app.type("\n", into: field)
        XCTAssertTrue(app.screen("capture.added").waitForExistence(timeout: 5), "Return adds and keeps Capture for the next")
        app.buttons["capture.add"].tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.buttons["Book studio"].waitForExistence(timeout: 5))
        app.buttons["Book studio"].tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(app.buttons["detail.when"].label.contains("Tomorrow · 18:00"))
        XCTAssertTrue(app.buttons["detail.labels"].label.contains("#travel"))
        XCTAssertTrue(app.buttons["detail.estimate"].label.contains("30 minutes"))
    }

    /// Someday over a typed date keeps the draft and its labels while saving
    /// a task with no day.
    @MainActor
    func testCaptureSomedayOverATypedDate() {
        let app = launch(environment: ["OpenlistOpenRoute": "inbox"])
        app.waitForScreen("screen.inbox", timeout: 20)
        app.dock("capture").tap()
        app.waitForScreen("screen.capture")
        let due = app.buttons["capture.dueDate"]
        let field = app.textViews["capture.field"]
        app.type("Order paint tomorrow #home", into: field)
        XCTAssertEqual(due.value as? String, "Tomorrow")
        due.tap()
        app.buttons["dateSheet.someday"].tap()
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Someday")
        XCTAssertEqual(field.value as? String, "Order paint tomorrow #home")
        app.buttons["capture.add"].tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.buttons["Order paint"].waitForExistence(timeout: 5))
        app.buttons["Order paint"].tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(app.buttons["detail.labels"].label.contains("#home"))
    }

    /// Filing (`PhoneInbox`) deals the Inbox oldest first, each capture on
    /// its card with a suggestion: Snooze sets it aside until tomorrow, a
    /// day changed on the card goes with it, File files it, and File all
    /// files the rest as suggested, one after another, as one step.
    @MainActor
    func testFilingOneByOne() {
        let app = launch()
        app.openInbox()
        snap(app, "inbox")
        app.buttons["inbox.triage"].tap()
        app.waitForScreen("screen.triage")
        let position = app.descendants(matching: .any)["triage.position"]
        let title = app.buttons["triage.title"]
        XCTAssertEqual(position.label, "1 of 6")
        XCTAssertEqual(title.label, "Gift ideas for Mika’s birthday")
        XCTAssertFalse(app.buttons["triage.trash"].exists)
        XCTAssertTrue(app.staticTexts["triage.source"].label.hasPrefix("From Quick capture"))
        snap(app, "triage")
        app.buttons["triage.snooze"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Snoozed “Gift ideas for Mika’s birthday” until tomorrow"]
            .waitForExistence(timeout: 5))
        expect(title, label: "Return the library books")
        XCTAssertEqual(position.label, "2 of 6")
        // The day changed on the card, in the date sheet, goes with it.
        app.buttons["triage.day"].tap()
        let sheet = app.screen("dateSheet")
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "The day chip opens the date sheet")
        XCTAssertTrue(app.buttons["dateSheet.deadline"].exists, "The date sheet as drawn, its Deadline row too")
        snap(app, "triage-date-sheet")
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "One tap sets it and closes")
        let tomorrow = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Tomorrow'"),
                                                 object: app.buttons["triage.day"])
        XCTAssertEqual(XCTWaiter().wait(for: [tomorrow], timeout: 5), .completed)
        XCTAssertEqual(title.label, "Return the library books", "Changing doesn't deal the next card")
        XCTAssertFalse(app.buttons["triage.fileAll"].exists, "File commits the edited day")
        snap(app, "triage-picked")
        app.buttons["triage.next"].tap()
        let moved = app.screen("tray").staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@",
                                                                        "Moved “Return the library books” to"))
        XCTAssertTrue(moved.firstMatch.waitForExistence(timeout: 5))
        expect(title, label: "Look into a standing desk for the study")
        app.buttons["triage.fileAll"].tap()
        XCTAssertTrue(app.staticTexts["All clear!"].waitForExistence(timeout: 15))
        let filed = app.screen("tray").staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "as suggested"))
        XCTAssertTrue(filed.firstMatch.waitForExistence(timeout: 5))
        snap(app, "triage-done")
        // Undo takes back File all's filings alone: the two cards dealt
        // before it stay dealt. The cover's tray, over the root's.
        let undo = app.buttons.matching(identifier: "tray.action").allElementsBoundByIndex.first(where: \.isHittable)
        XCTAssertNotNil(undo)
        undo?.tap()
        expect(title, label: "Look into a standing desk for the study")
        XCTAssertEqual(position.label, "3 of 6")
        app.buttons["triage.close"].tap()
        app.waitForScreen("screen.inbox")
    }

    /// No date deals the lists' tasks without a day: the day picked on the
    /// card dates it with File, with Undo; Snooze sets it aside.
    @MainActor
    func testTriageTasksWithoutADate() {
        let app = launch()
        app.openInbox()
        // In the Inbox's ⋯, beside Select.
        app.pickFromMenu("inbox.more", "3 without a date in your lists")
        app.waitForScreen("screen.triage")
        let position = app.descendants(matching: .any)["triage.position"]
        let title = app.buttons["triage.title"]
        XCTAssertEqual(position.label, "1 of 3")
        XCTAssertEqual(title.label, "Finish The Overstory")
        XCTAssertFalse(app.buttons["triage.list"].exists, "No date keeps the task in its list")
        XCTAssertFalse(app.buttons["triage.next"].isEnabled, "Nothing to file until it has a day")
        snap(app, "triage-undated")
        // Someday from the date sheet is somewhere to file it too.
        app.buttons["triage.day"].tap()
        XCTAssertTrue(app.buttons["dateSheet.someday"].waitForExistence(timeout: 5))
        app.buttons["dateSheet.someday"].tap()
        let someday = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Someday'"),
                                                object: app.buttons["triage.day"])
        XCTAssertEqual(XCTWaiter().wait(for: [someday], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["triage.next"].isEnabled)
        app.buttons["triage.day"].tap()
        XCTAssertTrue(app.buttons["dateSheet.tomorrow"].waitForExistence(timeout: 5))
        app.buttons["dateSheet.tomorrow"].tap()
        let tomorrow = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Tomorrow'"),
                                                 object: app.buttons["triage.day"])
        XCTAssertEqual(XCTWaiter().wait(for: [tomorrow], timeout: 5), .completed)
        XCTAssertEqual(title.label, "Finish The Overstory", "Changing the day doesn't file it")
        app.buttons["triage.next"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["“Finish The Overstory” for tomorrow"].waitForExistence(timeout: 5))
        expect(title, label: "Start Piranesi")
        XCTAssertEqual(position.label, "2 of 3")
        // The shell's tray is behind the cover too: Undo on the cover's.
        let undo = app.buttons.matching(identifier: "tray.action").allElementsBoundByIndex.first(where: \.isHittable)
        XCTAssertNotNil(undo)
        undo?.tap()
        expect(title, label: "Finish The Overstory")
        app.buttons["triage.close"].tap()
        app.waitForScreen("screen.inbox")
    }

    /// Short pulls cancel. A deliberate pull is the same reversible action
    /// as the button, and does not change the date.
    @MainActor
    func testPullDownOnUndatedCardMovesOnlyThatTaskToTrash() throws {
        let app = launch(environment: ["OpenlistOpenRoute": "triage:undated"])
        app.waitForScreen("screen.triage", timeout: 30)
        let title = app.buttons["triage.title"]
        expect(title, label: "Finish The Overstory")
        let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 70)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
        expect(title, label: "Finish The Overstory")
        XCTAssertFalse(app.buttons["tray.action"].exists)
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 8, dy: 170)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
        expect(title, label: "Start Piranesi")
        XCTAssertEqual(app.descendants(matching: .any)["triage.position"].label, "2 of 3")
        XCTAssertTrue(app.screen("tray").staticTexts["Moved “Finish The Overstory” to Trash"].waitForExistence(timeout: 5))
        let undo = try XCTUnwrap(app.buttons.matching(identifier: "tray.action").allElementsBoundByIndex.first(where: \.isHittable))
        undo.tap()
        expect(title, label: "Finish The Overstory")
        XCTAssertFalse(app.buttons["triage.next"].isEnabled)
        snap(app, "triage-pull-undo")
    }

    @MainActor
    func testHorizontalSwipesStillDateAndSnoozeUndatedCards() {
        let app = launch(environment: ["OpenlistOpenRoute": "triage:undated"])
        app.waitForScreen("screen.triage", timeout: 30)
        let title = app.buttons["triage.title"]
        func swipe(_ distance: CGFloat) {
            let start = title.coordinate(withNormalizedOffset: CGVector(dx: distance > 0 ? 0.15 : 0.85, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: distance, dy: 4)),
                        withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        swipe(150)
        expect(title, label: "Finish The Overstory")
        app.buttons["triage.day"].tap()
        XCTAssertTrue(app.buttons["dateSheet.tomorrow"].waitForExistence(timeout: 5))
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(app.buttons["triage.next"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        swipe(150)
        expect(title, label: "Start Piranesi")
        XCTAssertTrue(app.screen("tray").staticTexts["“Finish The Overstory” for tomorrow"].exists)
        swipe(-150)
        expect(title, label: "Share the OKR draft with leads")
        XCTAssertTrue(app.screen("tray").staticTexts["Snoozed “Start Piranesi” until tomorrow"].exists)
    }

    @MainActor
    func testScrollingBackUpALongCardDoesNotTrashIt() {
        let app = launch(environment: ["OpenlistOpenRoute": "triage:undated", "OpenlistLongTriageCard": "1"])
        app.waitForScreen("screen.triage", timeout: 30)
        let title = app.buttons["triage.title"]
        expect(title, label: "Finish The Overstory")
        let original = title.frame.minY
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        let higher = middle.withOffset(CGVector(dx: 0, dy: -220))
        middle.press(forDuration: 0.05, thenDragTo: higher, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertLessThan(title.frame.minY, original - 120, "An upward gesture must scroll a long note")
        // Even a long drag that continues beyond the top is just scrolling.
        higher.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 100)),
                     withVelocity: .slow, thenHoldForDuration: 0.3)
        expect(title, label: "Finish The Overstory")
        XCTAssertEqual(app.descendants(matching: .any)["triage.position"].label, "1 of 3")
        XCTAssertFalse(app.buttons["tray.action"].exists)
    }

    @MainActor
    func testDownwardDragDoesNotTrashAnInboxCard() {
        let app = launch(environment: ["OpenlistOpenRoute": "triage"])
        app.waitForScreen("screen.triage", timeout: 30)
        let title = app.buttons["triage.title"]
        let before = title.label
        let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 8, dy: 185)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
        expect(title, label: before)
        XCTAssertFalse(app.buttons["triage.trash"].exists)
        XCTAssertFalse(app.buttons["tray.action"].exists)
    }

    /// Trash works without a date, including on the final card. Undo brings
    /// back just that card and keeps the progress of the earlier decisions.
    @MainActor
    func testTrashWhileReviewingUndatedTasks() throws {
        let app = launch(environment: ["OpenlistOpenRoute": "triage:undated"])
        app.waitForScreen("screen.triage", timeout: 20)
        let position = app.descendants(matching: .any)["triage.position"]
        let title = app.buttons["triage.title"]
        let trash = app.buttons["triage.trash"]
        XCTAssertEqual(trash.label, "Move to Trash")
        XCTAssertFalse(app.buttons["triage.next"].isEnabled)
        trash.tap()
        expect(title, label: "Start Piranesi")
        XCTAssertEqual(position.label, "2 of 3")
        XCTAssertTrue(app.screen("tray").staticTexts["Moved “Finish The Overstory” to Trash"].waitForExistence(timeout: 5))
        snap(app, "triage-trashed")
        app.buttons["triage.snooze"].tap()
        expect(title, label: "Share the OKR draft with leads")
        app.typeKey("d", modifierFlags: [.command, .shift])
        XCTAssertTrue(app.staticTexts["Review complete"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["You went through 3 tasks."].exists)
        XCTAssertFalse(trash.exists)
        let undo = try XCTUnwrap(app.buttons.matching(identifier: "tray.action").allElementsBoundByIndex.first(where: \.isHittable))
        undo.tap()
        expect(title, label: "Share the OKR draft with leads")
        XCTAssertEqual(position.label, "3 of 3")
        app.buttons["triage.close"].tap()
        app.waitForScreen("screen.inbox")
        XCTAssertTrue(app.buttons["inbox.reviewUndated"].label.contains("Review 1 undated task"))
    }

    /// Finishing a pass by snoozing every capture leaves the Snoozed group.
    @MainActor
    func testSnoozedCapturesStayVisibleAfterFiling() {
        let app = launch(environment: ["OpenlistOpenRoute": "triage"])
        app.waitForScreen("screen.triage", timeout: 20)
        let position = app.descendants(matching: .any)["triage.position"]
        for index in 1...6 {
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "\(index) of 6"), object: position)
            XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 5), .completed, "Card \(index) of 6")
            app.buttons["triage.snooze"].tap()
        }
        XCTAssertTrue(app.staticTexts["All clear!"].waitForExistence(timeout: 5))
        app.buttons["triage.finished"].tap()
        app.waitForScreen("screen.inbox")
        XCTAssertFalse(app.buttons["inbox.triage"].exists)
        XCTAssertFalse(app.screen("inbox.empty").exists)
        XCTAssertTrue(app.screen("inbox.snoozed").waitForExistence(timeout: 5))
        snap(app, "inbox-all-snoozed")
    }

    private func expect(_ element: XCUIElement, label: String, file: StaticString = #filePath, line: UInt = #line) {
        let said = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [said], timeout: 5), .completed, "Expected \(label)", file: file, line: line)
    }

    // MARK: Lists

    @MainActor
    func testListPageFoldAndSelect() {
        let app = launch(environment: ["OpenlistOpenRoute": "list:Weekend in Kyoto"])
        app.waitForScreen("screen.list", timeout: 20)
        XCTAssertTrue(app.staticTexts["7 open · 2 of 9 done"].exists)

        func hasVisibleFrameAboveDock(_ element: XCUIElement) -> Bool {
            let screen = app.screen("screen.list")
            let dock = app.dock("capture")
            guard element.exists, screen.exists, dock.exists else { return false }
            let frame = element.frame
            let viewport = app.frame.intersection(screen.frame)
            return !frame.isEmpty && frame.minX >= viewport.minX && frame.maxX <= viewport.maxX
                && frame.minY >= viewport.minY && frame.maxY <= min(viewport.maxY, dock.frame.minY)
        }

        func isVisibleAboveDock(_ element: XCUIElement) -> Bool {
            hasVisibleFrameAboveDock(element) && element.isHittable
        }

        // A hittable offscreen button can still have its tap point beneath
        // the floating dock. Reveal the whole target before tapping it.
        let fold = app.buttons["1 done"]
        for _ in 0..<4 {
            if isVisibleAboveDock(fold) { break }
            app.swipeUp()
        }
        XCTAssertTrue(isVisibleAboveDock(fold), "The completed fold must be wholly visible above the dock")
        fold.tap()
        XCTAssertEqual(fold.value as? String, "Expanded")
        snap(app, "list-done-expanded-before-reveal")
        // Metadata below titles makes the list taller. Expanding a fold at
        // the viewport's edge can leave its completed row below the dock.
        let completedTitle = "Reply to Kasuga about the tatami room"
        let completed = app.buttons[completedTitle]
        for _ in 0..<4 {
            if hasVisibleFrameAboveDock(completed) { break }
            app.swipeUp()
        }
        XCTAssertTrue(completed.waitForExistence(timeout: 5))
        XCTAssertTrue(hasVisibleFrameAboveDock(completed), "The completed row must be wholly visible above the dock")
        snap(app, "list-done-open")
        let isHittable = completed.isHittable
        if !isHittable {
            let matches = app.buttons.matching(NSPredicate(format: "label == %@", completedTitle)).allElementsBoundByIndex
            let descriptions = matches.enumerated().map { index, element in
                "Match \(index): label=\(element.label), identifier=\(element.identifier), frame=\(element.frame), enabled=\(element.isEnabled), hittable=\(element.isHittable)"
            }
            let diagnostic = descriptions.joined(separator: "\n") + "\n" + app.debugDescription
            print(diagnostic)
            let attachment = XCTAttachment(string: diagnostic)
            attachment.name = "list-done-visible-row-not-hittable"
            attachment.lifetime = .keepAlways
            add(attachment)
            snap(app, "list-done-visible-row-not-hittable")
        }
        // Verify actual touch reachability even if AX reports no hit point
        // for this newly expanded row. Its exact title frame is already
        // wholly visible, and opening the matching detail is required.
        if isHittable {
            completed.tap()
        } else {
            let frame = completed.frame
            let origin = app.frame.origin
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.midX - origin.x, dy: frame.midY - origin.y)).tap()
        }
        app.waitForScreen("screen.taskDetail")
        XCTAssertEqual(app.textFields["detail.title"].value as? String, completedTitle)
        let back = app.buttons["Back to Weekend in Kyoto"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(back.isHittable)
        XCTAssertTrue(app.frame.intersection(app.screen("screen.taskDetail").frame).contains(back.frame))
        back.tap()
        app.waitForScreen("screen.list")
        // Select is in the list's ⋯ too, as well as a swipe left: the page
        // itself selects (`PhoneSelect`).
        app.pickFromMenu("list.options", "Select tasks")
        XCTAssertTrue(app.staticTexts["0 selected"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.screen("select.bar").waitForExistence(timeout: 5), "The select bar takes the dock's place")
        XCTAssertTrue(app.dock("capture").waitForNonExistence(timeout: 5))
        for title in ["Renew passports", "Reserve the Nishiki market tour", "Pick up JR passes at Kyoto Station"] {
            let row = app.buttons[title]
            for _ in 0..<4 where !row.isHittable { app.swipeUp() }
            row.tap()
        }
        XCTAssertTrue(app.staticTexts["3 selected"].waitForExistence(timeout: 5))
        snap(app, "select")
        app.buttons["select.Change date"].tap()
        XCTAssertTrue(app.screen("dateSheet").waitForExistence(timeout: 5), "The date sheet for them all")
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Tomorrow"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["select.count"].waitForNonExistence(timeout: 5), "Setting the date ends the selection")
        XCTAssertTrue(app.dock("capture").waitForExistence(timeout: 5))
    }

    // MARK: Task detail

    @MainActor
    func testTaskDetailEdits() {
        let app = launch()
        app.buttons["Write interview feedback for Priya"].tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(app.buttons["detail.when"].label.contains("Today"))
        XCTAssertTrue(app.buttons["detail.list"].label.contains("Hiring loop"))
        // + adds what it hasn't got: the flag, as the Flagged chip.
        app.buttons["detail.add"].tap()
        app.buttons["Flag"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Flagged “Write interview feedback for Priya”"].waitForExistence(timeout: 5))
        let flag = app.buttons["detail.flag"]
        XCTAssertTrue(flag.waitForExistence(timeout: 5))
        snap(app, "detail")
        // Flag and labels: a label's chip goes on, and the flag off.
        flag.tap()
        app.waitForScreen("sheet.labels")
        let travel = app.buttons["labels.label.travel"]
        let chipWidth = travel.frame.width
        let fieldTop = app.textFields["labels.new"].frame.minY
        travel.tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Added #travel · “Write interview feedback for Priya”"].waitForExistence(timeout: 5))
        XCTAssertTrue(travel.isSelected)
        XCTAssertEqual(travel.frame.width, chipWidth, accuracy: 1)
        XCTAssertEqual(app.textFields["labels.new"].frame.minY, fieldTop, accuracy: 1)
        // The row is one target: its switch end turns the flag off once.
        let flagged = app.descendants(matching: .any)["labels.flagged"].firstMatch
        XCTAssertEqual(flagged.value as? String, "On")
        flagged.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Unflagged “Write interview feedback for Priya”"].waitForExistence(timeout: 5))
        XCTAssertEqual(flagged.value as? String, "Off")
        // Put away from its grabber, as a person does.
        let sheet = app.descendants(matching: .any)["sheet.labels"]
        let grabber = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01))
        grabber.press(forDuration: 0.05, thenDragTo: grabber.withOffset(CGVector(dx: 0, dy: 500)))
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "The sheet goes")
        XCTAssertTrue(app.buttons["detail.labels"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["detail.labels"].label.contains("#travel"))
        XCTAssertFalse(app.buttons["detail.flag"].exists)
        app.buttons["detail.start"].tap()
        app.waitForScreen("screen.working")
        XCTAssertTrue(app.staticTexts["Write interview feedback for Priya"].exists)
    }

    /// Steps go in one after another from Add a step, and the estimate's
    /// chip picks another.
    @MainActor
    func testStepsAndEstimate() {
        let app = launch(environment: ["OpenlistOpenRoute": "task:Write interview feedback for Priya"])
        app.waitForScreen("screen.taskDetail", timeout: 45)
        let add = app.buttons["detail.addSubtaskStart"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        // XCTest can call a partly covered row hittable while the foot steals the tap.
        let foot = app.buttons["detail.start"]
        XCTAssertTrue(foot.waitForExistence(timeout: 5))
        if !add.isHittable || add.frame.maxY > foot.frame.minY { app.swipeUp() }
        XCTAssertTrue(add.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertLessThanOrEqual(add.frame.maxY, foot.frame.minY)
        add.tap()
        let field = app.textFields["detail.addSubtask"]
        XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 10))
        app.type("Collect interview notes\n", into: field)
        XCTAssertTrue(app.buttons["Collect interview notes"].waitForExistence(timeout: 5))
        app.type("Send to the hiring panel\n", into: field)
        XCTAssertTrue(app.buttons["Send to the hiring panel"].waitForExistence(timeout: 5))
        let steps = app.screen("detail.steps")
        XCTAssertTrue(steps.wait(for: \.label, toEqual: "Steps, 0 of 2 done", timeout: 5))
        app.buttons["Complete Collect interview notes"].tap()
        XCTAssertTrue(steps.wait(for: \.label, toEqual: "Steps, 1 of 2 done", timeout: 5))
        snap(app, "detail-subtasks")
        let estimate = app.buttons["detail.estimate"]
        XCTAssertTrue(estimate.waitForExistence(timeout: 5))
        XCTAssertTrue(estimate.label.contains("20 minutes"))
        estimate.tap()
        app.buttons["45 min"].tap()
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '45 minutes'"), object: estimate)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 5), .completed)
        snap(app, "detail-estimate")
    }

    /// Scrolled to its end, the task's last line, Add a step, stays clear
    /// of Trash and ▶ at its foot, never under them.
    @MainActor
    func testTaskDetailScrollsClearOfItsFoot() {
        let app = launch(environment: ["OpenlistOpenRoute": "task:Book the ryokan"])
        app.waitForScreen("screen.taskDetail", timeout: 45)
        let start = app.buttons["detail.start"]
        let trash = app.buttons["detail.trash"]
        let add = app.buttons["detail.addSubtaskStart"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        scrollToEnd(add, in: app)
        let gap = min(start.frame.minY, trash.frame.minY) - add.frame.maxY
        XCTAssertGreaterThanOrEqual(gap, 8, "Add a step must scroll clear of Trash and ▶")
    }

    // MARK: Find

    /// A label opens Find in the workspace so filtering, lifting and
    /// completing a row all work after Settings closes.
    @MainActor
    func testALabelFromSettingsOpensItsTasksWhereTheyWork() {
        let app = launch()
        app.pickFromMenu("today.options", "Settings")
        app.waitForScreen("screen.settings")
        let labels = app.buttons["settings.labels"]
        for _ in 0..<4 where !(labels.exists && labels.isHittable) { app.swipeUp() }
        labels.tap()
        let travel = app.buttons["settings.label.travel"]
        XCTAssertTrue(travel.waitForExistence(timeout: 5))
        travel.tap()
        app.waitForScreen("screen.find")
        app.waitForScreenToClose("screen.settings")
        // Every #travel task is in one list: the header names it once.
        XCTAssertTrue(app.staticTexts["4 tasks in Weekend in Kyoto"].waitForExistence(timeout: 5))
        snap(app, "find")
        app.buttons["find.filter.done"].tap()
        XCTAssertTrue(results(beginningWith: "5 tasks", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Reply to Kasuga about the tatami room"].exists)
        app.buttons["find.filter.done"].tap()
        XCTAssertTrue(results(beginningWith: "4 tasks", in: app).waitForExistence(timeout: 5))
        app.buttons["find.filter.flagged"].tap()
        XCTAssertTrue(results(beginningWith: "1 task", in: app).waitForExistence(timeout: 5))
        app.buttons["find.filter.flagged"].tap()
        XCTAssertTrue(results(beginningWith: "4 tasks", in: app).waitForExistence(timeout: 5))
        let row = app.buttons["Reserve the Nishiki market tour"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.press(forDuration: 1)
        let lift = app.screen("lift")
        XCTAssertTrue(lift.waitForExistence(timeout: 5), "A held row lifts, in sight")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        XCTAssertTrue(lift.waitForNonExistence(timeout: 5), "and is put down")
        let tick = app.buttons["Complete Reserve the Nishiki market tour"]
        XCTAssertTrue(tick.waitForExistence(timeout: 5))
        tick.tap()
        XCTAssertTrue(app.buttons["row.undo"].waitForExistence(timeout: 5), "A tick ticks")
    }

    /// Find's results header: "4 tasks", with "in <list>" after when they share one.
    @MainActor
    private func results(beginningWith count: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", count, count + " in ")).firstMatch
    }

    // MARK: Activity, Settings and Trash

    @MainActor
    func testActivityDays() {
        let app = launch()
        openActivityFromToday(in: app)
        XCTAssertEqual(app.staticTexts["activity.summary"].label, "6-day streak")
        XCTAssertTrue(app.descendants(matching: .any)["activity.heatmap"].exists)
        snap(app, "activity")
        let tuesday = XCUIApplication.fixtureDay(22)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", tuesday)).firstMatch.tap()
        XCTAssertTrue(app.staticTexts[tuesday].waitForExistence(timeout: 5))
        XCTAssertTrue(app.element(beginningWith: "Compare Gion vs Arashiyama").exists)
        // Search finished tasks: across the twelve weeks.
        let search = app.textFields["activity.search"]
        search.tap()
        app.type("standup", into: search)
        XCTAssertTrue(app.staticTexts["1 found"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.element(beginningWith: "Standup notes").exists)
    }

    /// Holding the Today tab's ring opens Activity, from any tab.
    @MainActor
    func testTheTodayRingOpensActivity() {
        let app = launch()
        app.dock("lists").tap()
        app.waitForScreen("screen.lists")
        app.dock("today").press(forDuration: 0.8)
        app.waitForScreen("screen.activity")
        XCTAssertEqual(app.staticTexts["activity.summary"].label, "6-day streak")
        app.buttons["Back to Today"].tap()
        app.waitForScreen("screen.today")
    }

    @MainActor
    func testSettingsAndTrash() {
        let app = launch(environment: ["OpenlistOpenRoute": "settings"])
        app.waitForScreen("screen.settings", timeout: 20)
        XCTAssertEqual(app.buttons["settings.planHours"].value as? String, "09–17")
        XCTAssertEqual(app.buttons["settings.appearance"].value as? String, "Auto")
        snap(app, "settings")
        app.buttons["settings.appearance"].tap()
        app.waitForScreen("screen.settings.appearance")
        app.buttons["settings.appearance.dark"].tap()
        app.buttons["Back to Settings"].tap()
        XCTAssertEqual(app.buttons["settings.appearance"].value as? String, "Dark")
        app.buttons["settings.trash"].tap()
        app.waitForScreen("screen.trash")
        let summary = app.staticTexts["trash.summary"]
        XCTAssertTrue(summary.wait(for: \.label, toEqual: "3 items · kept until you empty it", timeout: 5))
        app.buttons["trash.restore"].firstMatch.tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Restored to Q3 planning"].waitForExistence(timeout: 5))
        XCTAssertTrue(summary.wait(for: \.label, toEqual: "2 items · kept until you empty it", timeout: 10))
        snap(app, "trash")
        app.staticTexts["Old packing list draft"].press(forDuration: 1.0)
        app.buttons["Erase for good"].tap()
        app.buttons["Erase"].tap()
        XCTAssertTrue(summary.wait(for: \.label, toEqual: "1 item · kept until you empty it", timeout: 10))
        app.buttons["Back to Settings"].tap()
        app.waitForScreen("screen.settings")
    }

    // MARK: Layout

    /// Scrolled to its end, a tab's page leaves its last row clear of the
    /// dock, 40 pt above it as the design's `.scroll` pads it, never under it
    /// and never twice that.
    @MainActor
    func testLongPagesScrollClearOfTheDock() {
        let app = launch()
        // Done today folds at Today's end.
        let lastRow = app.buttons["today.done"]
        XCTAssertTrue(lastRow.waitForExistence(timeout: 10))
        scrollToEnd(lastRow, in: app)
        snap(app, "today-scrolled")
        let dock = app.otherElements["Main"]
        XCTAssertTrue(dock.exists)
        // The tab bar's 6 pt padding sits between its buttons and the capsule's edge.
        let gap = dock.frame.minY - lastRow.frame.maxY
        XCTAssertGreaterThanOrEqual(gap, 20, "The page's end scrolls under the dock")
        XCTAssertLessThanOrEqual(gap, 70, "The page leaves the dock's room twice")
    }

    // MARK: Helpers

    @MainActor
    private func launch(environment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication.reviewSession(environment: environment)
        app.launch()
        // The first launch after the simulator boots can be slow.
        if environment["OpenlistOpenRoute"] == nil { app.waitForScreen("screen.today", timeout: 45) }
        return app
    }

    @MainActor
    private func openActivityFromToday(in app: XCUIApplication) {
        let fold = app.buttons["today.done"]
        revealTodayControl(fold, in: app)
        if fold.value as? String == "Collapsed" { fold.tap() }
        let activity = app.buttons["today.activity"]
        revealTodayControl(activity, in: app)
        activity.tap()
        app.waitForScreen("screen.activity")
    }

    /// The last row has reached its resting position once an additional
    /// swipe leaves it in place. Measure the gap at that position.
    @MainActor
    private func scrollToEnd(_ row: XCUIElement, in app: XCUIApplication,
                             file: StaticString = #filePath, line: UInt = #line) {
        var previous: CGFloat?
        for _ in 0..<4 {
            app.swipeUp()
            guard row.exists && row.isHittable else { continue }
            let bottom = row.frame.maxY
            if let previous, abs(previous - bottom) < 1 { return }
            previous = bottom
        }
        XCTFail("The last row did not settle in reach", file: file, line: line)
    }

    @MainActor
    private func revealTodayControl(_ element: XCUIElement, in app: XCUIApplication) {
        var viewport = app.frame
        let dock = app.dock("capture")
        viewport.size.height = dock.frame.minY - viewport.minY
        for _ in 0..<6 {
            let frame = element.exists ? element.frame : .zero
            if !frame.isEmpty, viewport.contains(frame), element.isHittable { return }
            if !frame.isEmpty && frame.minY < viewport.minY { app.swipeDown() } else { app.swipeUp() }
        }
        XCTFail("The Today control must be visible above the dock: \(element)")
    }

    /// The screen now, attached to the test and, with a folder given, saved.
    @MainActor
    private func snap(_ app: XCUIApplication, _ name: String) {
        reviewShot(app, name, settle: 600_000)
    }
}

extension XCUIApplication {
    /// Any element whose label starts with `prefix`: a row read as one, with
    /// its time or detail after the title.
    func element(beginningWith prefix: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }
}
