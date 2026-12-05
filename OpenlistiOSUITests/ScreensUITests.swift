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

    /// A tick dwells with Undo in the tray; Undo takes it back.
    @MainActor
    func testTodayTickAndUndo() {
        let app = launch()
        let tick = app.buttons["Complete Fix the dripping bathroom tap"]
        XCTAssertTrue(tick.waitForExistence(timeout: 5))
        // The third late row starts under the dock, below the ring and the
        // Now card, where a tap lands on the dock; the dock doesn't stop
        // XCUITest calling it hittable, so it's brought above the dock's top.
        revealTodayControl(tick, in: app)
        tick.tap()
        let tray = app.screen("tray")
        XCTAssertTrue(tray.waitForExistence(timeout: 5))
        XCTAssertTrue(tray.staticTexts["Completed “Fix the dripping bathroom tap”"].waitForExistence(timeout: 5))
        snap(app, "today-tray")
        app.buttons["tray.action"].tap()
        XCTAssertTrue(app.buttons["Complete Fix the dripping bathroom tap"].waitForExistence(timeout: 5))
    }

    /// Everything done leaves Today clear, with a look at tomorrow.
    @MainActor
    func testTodayClears() {
        let app = launch(environment: ["OpenlistOpenRoute": "working"])
        app.waitForScreen("screen.working", timeout: 20)
        app.buttons["working.done"].tap()
        app.waitForScreenToClose("screen.working")
        app.waitForScreen("screen.today")
        let open = NSPredicate(format: "label BEGINSWITH 'Complete '")
        var ticked = 0
        // Ticks whichever open task can be tapped: the last tick's message
        // stays up in UI tests and can cover the next row, low on Today
        // under its ring and Now card, and a row leaving has no frame.
        var tries = 0
        while app.buttons.matching(open).count > 0, ticked < 25, tries < 50 {
            tries += 1
            let rows = app.buttons.matching(open).allElementsBoundByIndex.filter {
                $0.exists && $0.frame.width > 1 && $0.frame.height > 1
            }
            guard let first = rows.first else {
                usleep(300_000)
                continue
            }
            // On the page and not under the tray, else the page scrolls to it.
            if let next = rows.first(where: { app.frame.contains($0.frame) && $0.isHittable }) {
                next.tap()
                ticked += 1
            } else if app.otherElements.matching(identifier: "tray").allElementsBoundByIndex.contains(where: \.isHittable) {
                app.dismissTray()
            } else if first.frame.minY < app.frame.midY {
                app.swipeDown()
            } else {
                app.swipeUp()
            }
        }
        XCTAssertTrue(app.staticTexts["Today is clear"].waitForExistence(timeout: 15))
        snap(app, "today-clear")
        let tomorrow = app.buttons["Look at tomorrow"]
        revealTodayControl(tomorrow, in: app)
        tomorrow.tap()
        let timeline = app.waitForScreen("screen.timeline")
        XCTAssertTrue(timeline.buttons[XCUIApplication.fixtureDay(24)].isSelected, "Tomorrow opens on the Timeline")
    }

    /// Today has no days to browse; the Timeline does, and Today stays today.
    @MainActor
    func testTimelineBrowsesDaysAndTodayStaysToday() {
        let app = launch()
        let today = app.screen("screen.today")
        let wednesday = XCUIApplication.fixtureDay(23) + ", Today"
        let friday = XCUIApplication.fixtureDay(25)
        XCTAssertFalse(today.buttons["today.previousDay"].exists)
        XCTAssertFalse(today.buttons[wednesday].exists)

        today.buttons["today.timeline"].tap()
        let timeline = app.waitForScreen("screen.timeline")
        // Today's own day says so after its date, as VoiceOver hears it.
        XCTAssertTrue(timeline.buttons[wednesday].isSelected)
        timeline.buttons[friday].tap()
        XCTAssertTrue(timeline.buttons[friday].isSelected)
        snap(app, "timeline-nearby-day")
        timeline.buttons["timeline.list"].tap()

        app.waitForScreen("screen.today")
        XCTAssertTrue(today.buttons["Order new water filters"].waitForExistence(timeout: 5))
        XCTAssertFalse(today.buttons["Prep board update slides"].exists)

        today.buttons["today.timeline"].tap()
        app.waitForScreen("screen.timeline")
        XCTAssertTrue(timeline.buttons[wednesday].isSelected, "From Today, the Timeline opens on today")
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
    func testTimelineDaysAndPlanning() {
        let app = launch()
        app.buttons["today.timeline"].tap()
        app.waitForScreen("screen.timeline")
        XCTAssertTrue(app.element(beginningWith: "Draft Q3 OKRs, Now ·").exists)
        XCTAssertTrue(app.element(beginningWith: "Design sync, meeting, 14:00 to 15:00").exists)
        snap(app, "timeline")
        app.buttons["timeline.toPlan"].tap()
        XCTAssertTrue(app.screen("tray").waitForExistence(timeout: 5))
        snap(app, "timeline-planned")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Friday'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Fri"].waitForExistence(timeout: 5))
        app.buttons["timeline.list"].tap()
        app.waitForScreen("screen.today")
    }

    /// A task to plan, held and dropped on the timeline, lands at the time
    /// under the finger; a planned block moves the same way.
    @MainActor
    func testTimelineDragToPlan() {
        let app = launch()
        app.buttons["today.timeline"].tap()
        app.waitForScreen("screen.timeline")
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

    /// Pause shows its glyph alone; Paused and Resume follow.
    @MainActor
    func testWorkingPauseAndResume() {
        let app = launch()
        app.buttons["Open Working"].tap()
        app.waitForScreen("screen.working")
        let pause = app.buttons["working.pause"]
        XCTAssertEqual(pause.label, "Pause")
        pause.tap()
        XCTAssertTrue(app.staticTexts["Paused"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["working.pause"].label, "Resume")
        snap(app, "working-paused")
        app.buttons["working.pause"].tap()
        XCTAssertTrue(app.staticTexts["Working"].waitForExistence(timeout: 5))
        app.buttons["working.close"].tap()
        app.waitForScreenToClose("screen.working")
    }

    // MARK: Capture and Inbox

    @MainActor
    func testQuickAddUsesTheTimelinesDayUnlessTheTitleNamesAnotherDay() {
        let app = launch()
        app.buttons["today.timeline"].tap()
        let timeline = app.waitForScreen("screen.timeline")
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
        capture.buttons["Add"].tap()
        app.waitForScreenToClose("screen.capture")

        XCTAssertTrue(friday.isSelected)
        let chips = app.buttons.matching(identifier: "plan.chip")
        showEveryChipToPlan(app)
        XCTAssertTrue(chips.matching(NSPredicate(format: "label BEGINSWITH %@", fridayTitle)).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(chips.matching(NSPredicate(format: "label BEGINSWITH %@", thursdayTitle)).firstMatch.exists)

        timeline.buttons[XCUIApplication.fixtureDay(24)].tap()
        showEveryChipToPlan(app)
        XCTAssertTrue(chips.matching(NSPredicate(format: "label BEGINSWITH %@", thursdayTitle)).firstMatch.waitForExistence(timeout: 5))
    }

    /// The tasks to plan wrap onto two rows, the rest behind a "+N" chip:
    /// shows them all where there is one.
    @MainActor
    private func showEveryChipToPlan(_ app: XCUIApplication) {
        let more = app.buttons.matching(identifier: "plan.more")
            .matching(NSPredicate(format: "label ENDSWITH %@", "more to plan")).firstMatch
        if more.waitForExistence(timeout: 2) { more.tap() }
    }

    @MainActor
    func testCaptureTypesTokensAndAdds() throws {
        let app = launch()
        app.dock("capture").tap()
        app.waitForScreen("screen.capture")
        let field = app.textViews["capture.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.type("Buy yen for the trip fri 6pm ~15m #travel", into: field)
        XCTAssertTrue(app.element(beginningWith: "Saves as Fri 25, 18:00, 15 min, #travel").waitForExistence(timeout: 5))
        snap(app, "capture")
        // Return adds and clears the field for the next task; Done closes.
        app.type("\n", into: field)
        let added = app.screen("capture.added")
        XCTAssertTrue(added.waitForExistence(timeout: 5))
        XCTAssertTrue(added.label.contains("Added “Buy yen for the trip” to Inbox"))
        // Empty for the next task; VoiceOver still names the field "New task".
        XCTAssertEqual(field.value as? String, "")
        XCTAssertEqual(field.label, "New task")
        app.screen("screen.capture").buttons["Done"].tap()
        app.waitForScreenToClose("screen.capture")
        app.dock("inbox").tap()
        app.waitForScreen("screen.inbox")
        XCTAssertTrue(app.staticTexts["7 to triage"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Buy yen for the trip"].exists)
    }

    /// A date is optional; quick days and the calendar's time option feed
    /// the date preview and the task Add saves.
    @MainActor
    func testCapturePicksDueDateAndAdds() {
        let app = launch(environment: ["OpenlistOpenRoute": "inbox"])
        app.waitForScreen("screen.inbox", timeout: 20)
        app.dock("capture").tap()
        app.waitForScreen("screen.capture")
        let due = app.buttons["capture.dueDate"]
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "None")
        app.type("Book a haircut", into: app.textViews["capture.field"])
        due.tap()
        for day in ["Today", "Tomorrow", "This weekend", "Next week"] {
            XCTAssertTrue(app.buttons[day].waitForExistence(timeout: 5))
        }
        app.buttons["Tomorrow"].tap()
        XCTAssertEqual(due.value as? String, "Tomorrow")
        snap(app, "capture-due-tomorrow")
        due.tap()
        app.buttons["Choose date & time…"].tap()
        // The picker opens in the sheet, in place of the field.
        let picker = app.waitForScreen("screen.capture")
        let day = app.datePickers["duePicker.day"]
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        picker.buttons["Next week"].tap()
        let includesTime = picker.switches["duePicker.includesTime"]
        XCTAssertEqual(includesTime.value as? String, "0")
        includesTime.tap()
        XCTAssertEqual(includesTime.value as? String, "1")
        picker.buttons["Set"].tap()
        XCTAssertTrue(day.waitForNonExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Mon 28, 00:00")
        app.screen("screen.capture").buttons["Add"].tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.buttons["Book a haircut"].waitForExistence(timeout: 5))
        app.buttons["Book a haircut"].tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(app.buttons["detail.when"].label.contains("Mon 28, 00:00"))
    }

    /// Picking a day overrides date words but keeps the original draft;
    /// cancelling the calendar keeps the draft, which Return then saves.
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
        app.buttons["Tomorrow"].tap()
        XCTAssertEqual(due.value as? String, "Tomorrow, 18:00")
        XCTAssertEqual(field.value as? String, "Book studio fri 6pm ~30m #travel")
        due.tap()
        app.buttons["Choose date & time…"].tap()
        let picker = app.waitForScreen("screen.capture")
        let day = app.datePickers["duePicker.day"]
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        picker.buttons["Next week"].tap()
        picker.buttons["Cancel"].tap()
        XCTAssertTrue(day.waitForNonExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Tomorrow, 18:00")
        XCTAssertEqual(field.value as? String, "Book studio fri 6pm ~30m #travel")
        field.tap()
        app.type("\n", into: field)
        XCTAssertTrue(app.screen("capture.added").waitForExistence(timeout: 5), "Return adds and keeps Capture for the next")
        app.screen("screen.capture").buttons["Done"].tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.buttons["Book studio"].waitForExistence(timeout: 5))
        app.buttons["Book studio"].tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(app.buttons["detail.when"].label.contains("Tomorrow, 18:00"))
        XCTAssertTrue(app.buttons["detail.labels"].label.contains("#travel"))
        XCTAssertEqual(app.sliders["detail.estimate"].value as? String, "30 minutes")
    }

    /// A swipe down, often meant only to lower the keyboard, keeps a draft
    /// and asks, as Cancel does; Discard closes the sheet and throws it away.
    @MainActor
    func testCaptureSwipeDownKeepsDraft() {
        let app = launch(environment: ["OpenlistOpenRoute": "inbox"])
        app.waitForScreen("screen.inbox", timeout: 20)
        app.dock("capture").tap()
        let sheet = app.waitForScreen("screen.capture")
        let field = app.textViews["capture.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.type("Water the balcony plants", into: field)
        let top = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 480)))
        let discard = app.buttons["Discard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5), "A swipe down with a draft asks first")
        XCTAssertTrue(sheet.exists, "A swipe down must not discard a typed draft")
        XCTAssertEqual(field.value as? String, "Water the balcony plants")
        discard.tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertFalse(app.buttons["Water the balcony plants"].exists)
    }

    /// Clearing a typed date keeps the draft and its labels while saving
    /// an undated task.
    @MainActor
    func testCaptureClearTypedDate() {
        let app = launch(environment: ["OpenlistOpenRoute": "inbox"])
        app.waitForScreen("screen.inbox", timeout: 20)
        app.dock("capture").tap()
        app.waitForScreen("screen.capture")
        let due = app.buttons["capture.dueDate"]
        let field = app.textViews["capture.field"]
        app.type("Order paint tomorrow #home", into: field)
        XCTAssertEqual(due.value as? String, "Tomorrow")
        due.tap()
        app.buttons["Clear date"].tap()
        XCTAssertEqual(due.value as? String, "None")
        XCTAssertEqual(field.value as? String, "Order paint tomorrow #home")
        app.screen("screen.capture").buttons["Add"].tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.buttons["Order paint"].waitForExistence(timeout: 5))
        app.buttons["Order paint"].tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(app.buttons["detail.when"].label.contains("None"))
        XCTAssertTrue(app.buttons["detail.labels"].label.contains("#home"))
    }

    /// Triage deals the Inbox oldest first; each choice moves on.
    @MainActor
    func testTriageOneByOne() {
        let app = launch()
        app.dock("inbox").tap()
        app.waitForScreen("screen.inbox")
        snap(app, "inbox")
        app.buttons["inbox.triage"].tap()
        app.waitForScreen("screen.triage")
        XCTAssertEqual(app.staticTexts["triage.position"].label, "1 of 6")
        XCTAssertTrue(app.staticTexts["Gift ideas for Mika’s birthday"].exists)
        snap(app, "triage")
        app.buttons["triage.later"].tap()
        XCTAssertTrue(app.staticTexts["Return the library books"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["triage.position"].label, "2 of 6")
        // A day alone: picked, then Next; it waits in the Inbox.
        app.buttons["Tomorrow"].tap()
        XCTAssertFalse(app.buttons["triage.later"].exists, "Next takes Later's place once something is picked")
        app.buttons["triage.next"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["“Return the library books” due tomorrow"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Look into a standing desk for the study"].waitForExistence(timeout: 5))
        // A list and a day, both picked, filed as one step.
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Home'")).firstMatch.tap()
        app.buttons["Tomorrow"].tap()
        XCTAssertTrue(app.staticTexts["Look into a standing desk for the study"].exists, "Picking doesn't deal the next card")
        snap(app, "triage-picked")
        app.buttons["triage.next"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved “Look into a standing desk for the study” to Home, due tomorrow"]
            .waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Call the dentist back about the crown"].waitForExistence(timeout: 5))
        app.buttons["triage.done"].tap()
        XCTAssertTrue(app.staticTexts["Cancel the gym trial before it renews"].waitForExistence(timeout: 5))
        app.buttons["triage.delete"].tap()
        XCTAssertTrue(app.staticTexts["Send Jun the photos from Nara"].waitForExistence(timeout: 5))
        app.buttons["triage.later"].tap()
        XCTAssertTrue(app.staticTexts["Inbox triaged"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["6 reviewed this session."].exists)
        snap(app, "triage-done")
        app.buttons["Back to Inbox"].tap()
        app.waitForScreen("screen.inbox")
    }

    /// No date deals the lists' tasks without a day, one tap a card: a day
    /// dates it, with Undo; Skip leaves it until it's reviewed again. The
    /// switch goes back to the Inbox's cards.
    @MainActor
    func testTriageTasksWithoutADate() {
        let app = launch()
        app.dock("inbox").tap()
        app.waitForScreen("screen.inbox")
        let undated = app.buttons["inbox.undated"]
        XCTAssertTrue(undated.waitForExistence(timeout: 5))
        XCTAssertEqual(undated.label, "4 without a date in your lists")
        // Under the captures, clear of the dock.
        app.screen("screen.inbox").swipeUp()
        undated.tap()
        app.waitForScreen("screen.triage")
        XCTAssertTrue(app.buttons["triage.mode.undated"].isSelected)
        XCTAssertFalse(app.buttons["triage.mode.inbox"].isSelected)
        let position = app.staticTexts["triage.position"]
        XCTAssertEqual(position.label, "1 of 4")
        XCTAssertTrue(app.staticTexts["Book the ryokan"].exists)
        XCTAssertFalse(app.staticTexts["Move to"].exists, "No date only asks when")
        snap(app, "triage-undated")
        // A day's chip dates the card at once; Undo brings it back.
        app.buttons["Tomorrow"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["“Book the ryokan” due tomorrow"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Finish The Overstory"].waitForExistence(timeout: 5))
        XCTAssertEqual(position.label, "2 of 4")
        // The shell's tray is behind the cover too: Undo on the cover's.
        let undo = app.buttons.matching(identifier: "tray.action").allElementsBoundByIndex.first(where: \.isHittable)
        XCTAssertNotNil(undo)
        undo?.tap()
        XCTAssertTrue(app.staticTexts["Book the ryokan"].waitForExistence(timeout: 5))
        XCTAssertEqual(position.label, "1 of 4")
        app.buttons["triage.later"].tap()
        XCTAssertTrue(app.staticTexts["Finish The Overstory"].waitForExistence(timeout: 5))
        // The picker's day, once it's set.
        app.buttons["Pick a date"].tap()
        app.buttons["Set"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["“Finish The Overstory” due today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Start Piranesi"].waitForExistence(timeout: 5))
        XCTAssertEqual(position.label, "3 of 4")
        app.buttons["triage.done"].tap()
        XCTAssertTrue(app.staticTexts["Share the OKR draft with leads"].waitForExistence(timeout: 5))
        app.buttons["triage.delete"].tap()
        XCTAssertTrue(app.staticTexts["All triaged"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["4 reviewed this session."].exists)
        snap(app, "triage-undated-done")
        // What Skip set aside comes round again.
        app.buttons["Review what you skipped"].tap()
        XCTAssertTrue(app.staticTexts["Book the ryokan"].waitForExistence(timeout: 5))
        XCTAssertEqual(position.label, "4 of 4")
        // The Inbox's pass, on the switch.
        app.buttons["triage.mode.inbox"].tap()
        XCTAssertTrue(app.staticTexts["Gift ideas for Mika’s birthday"].waitForExistence(timeout: 5))
        XCTAssertEqual(position.label, "1 of 6")
        XCTAssertTrue(app.staticTexts["Move to"].exists)
        app.buttons["triage.close"].tap()
        app.waitForScreen("screen.inbox")
        XCTAssertEqual(app.buttons["inbox.undated"].label, "1 without a date in your lists")
    }

    /// With the Inbox emptied, No date is still a tap away from it.
    @MainActor
    func testNoDateFromAnEmptyInbox() {
        let app = launch(environment: ["OpenlistOpenRoute": "triage"])
        app.waitForScreen("screen.triage", timeout: 20)
        let position = app.staticTexts["triage.position"]
        for index in 1...6 {
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "\(index) of 6"), object: position)
            XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 5), .completed, "Card \(index) of 6")
            app.buttons["triage.delete"].tap()
        }
        XCTAssertTrue(app.staticTexts["Inbox triaged"].waitForExistence(timeout: 5))
        app.buttons["Back to Inbox"].tap()
        app.waitForScreen("screen.inbox")
        XCTAssertTrue(app.staticTexts["Inbox is empty"].waitForExistence(timeout: 5))
        let undated = app.buttons["inbox.undated"]
        XCTAssertTrue(undated.waitForExistence(timeout: 5))
        XCTAssertTrue(undated.isHittable)
        snap(app, "inbox-empty-undated")
        // The last delete's message covers the link on an empty Inbox.
        app.dismissTray()
        undated.tap()
        app.waitForScreen("screen.triage")
        XCTAssertTrue(app.buttons["triage.mode.undated"].isSelected)
        XCTAssertTrue(app.staticTexts["Book the ryokan"].waitForExistence(timeout: 5))
        app.buttons["triage.mode.inbox"].tap()
        XCTAssertTrue(app.staticTexts["Inbox triaged"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Nothing is waiting in the Inbox."].exists)
    }

    // MARK: Lists

    @MainActor
    func testListPageFoldAndSelect() {
        let app = launch(environment: ["OpenlistOpenRoute": "list:Weekend in Kyoto"])
        app.waitForScreen("screen.list", timeout: 20)
        XCTAssertTrue(app.staticTexts["7 open"].exists)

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
        let select = app.buttons["list.select"]
        for _ in 0..<4 {
            if isVisibleAboveDock(select) { break }
            app.swipeDown()
        }
        XCTAssertTrue(isVisibleAboveDock(select), "The Select header control must be wholly visible before tapping")
        select.tap()
        app.waitForScreen("screen.select")
        XCTAssertFalse(app.dock("capture").exists, "The bulk bar takes the dock's place")
        for title in ["Renew passports", "Reserve the Nishiki market tour", "Pick up JR passes at Kyoto Station"] {
            app.descendants(matching: .any).matching(identifier: "select.row")
                .matching(NSPredicate(format: "label == %@", title)).firstMatch.tap()
        }
        XCTAssertTrue(app.staticTexts["3 selected"].waitForExistence(timeout: 5))
        snap(app, "select")
        app.buttons["Move to tomorrow"].tap()
        app.waitForScreenToClose("screen.select")
        XCTAssertTrue(app.screen("tray").staticTexts["3 tasks due tomorrow"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.dock("capture").waitForExistence(timeout: 5))
    }

    @MainActor
    func testNewList() {
        let app = launch(environment: ["OpenlistOpenRoute": "lists"])
        app.waitForScreen("screen.lists", timeout: 20)
        snap(app, "lists")
        app.buttons["lists.new"].tap()
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        app.type("Garden", into: name)
        app.alerts.buttons["Create"].tap()
        app.waitForScreen("screen.list")
        XCTAssertTrue(app.staticTexts["Nothing here yet"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.dock("capture").label, "New task in Garden")
    }

    // MARK: Task detail

    @MainActor
    func testTaskDetailEdits() {
        let app = launch()
        app.buttons["Write interview feedback for Priya"].tap()
        app.waitForScreen("screen.taskDetail")
        app.buttons["detail.star"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Starred “Write interview feedback for Priya”"].waitForExistence(timeout: 5))
        // Due today, it's on Today by its date: Plan for today shows On and
        // can't be turned off. Planning a task without a date is in
        // TaskSwipeUITests and TaskDetailContextUITests.
        let plan = app.switches["detail.plan"]
        XCTAssertEqual(plan.value as? String, "1")
        XCTAssertFalse(plan.isEnabled, "A task due today is on Today whatever Plan for today says")
        snap(app, "detail")
        app.buttons["detail.labels"].tap()
        XCTAssertTrue(app.buttons["#travel"].waitForExistence(timeout: 5))
        app.buttons["#travel"].tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["detail.labels"].waitForExistence(timeout: 5))
        app.buttons["detail.start"].tap()
        app.waitForScreen("screen.working")
        XCTAssertTrue(app.staticTexts["Write interview feedback for Priya"].exists)
    }

    /// Subtasks go in one after another from the row under them, and the
    /// estimate slides.
    @MainActor
    func testSubtasksAndEstimate() {
        let app = launch()
        app.buttons["Write interview feedback for Priya"].tap()
        app.waitForScreen("screen.taskDetail")
        app.buttons["detail.addSubtaskStart"].tap()
        let field = app.textFields["detail.addSubtask"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.type("Collect interview notes\n", into: field)
        XCTAssertTrue(app.buttons["Collect interview notes"].waitForExistence(timeout: 5))
        app.type("Send to the hiring panel\n", into: field)
        XCTAssertTrue(app.buttons["Send to the hiring panel"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["detail.subtaskCount"].label, "0 of 2")
        snap(app, "detail-subtasks")
        let estimate = app.sliders["detail.estimate"]
        XCTAssertTrue(estimate.waitForExistence(timeout: 5))
        XCTAssertEqual(estimate.value as? String, "20 minutes")
        estimate.adjust(toNormalizedSliderPosition: 0.5)
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != '20 minutes'"), object: estimate)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 5), .completed)
        snap(app, "detail-estimate")
    }

    /// History is the task's own, with all activity a step on.
    @MainActor
    func testTaskDetailHistoryOpensActivity() {
        let app = launch()
        app.buttons["Write interview feedback for Priya"].tap()
        app.waitForScreen("screen.taskDetail")
        // Scrolled clear of Trash and Start working, which stand over the
        // page's foot, as a person would before tapping it.
        let history = app.buttons["detail.history"]
        let trash = app.buttons["detail.trash"]
        for _ in 0..<6 where !(history.isHittable && history.frame.maxY <= trash.frame.minY) { app.swipeUp() }
        history.tap()
        app.waitForScreen("screen.taskHistory")
        app.buttons["history.activity"].tap()
        app.waitForScreen("screen.activity")
        app.buttons["Back to History"].tap()
        app.waitForScreen("screen.taskHistory")
        app.buttons["Back to Write interview feedback for Priya"].tap()
        app.waitForScreen("screen.taskDetail")
    }

    /// Scrolled to its end, Task detail leaves History, its last card, at
    /// least 16 pt clear of Trash and Start working, never under them.
    @MainActor
    func testTaskDetailScrollsClearOfItsBar() {
        let app = launch(environment: ["OpenlistOpenRoute": "task:Write interview feedback for Priya"])
        app.waitForScreen("screen.taskDetail", timeout: 45)
        let start = app.buttons["detail.start"]
        let trash = app.buttons["detail.trash"]
        let history = app.buttons["detail.history"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        for _ in 0..<3 { app.swipeUp() }
        sleep(1)
        XCTAssertTrue(history.isHittable)
        let gap = min(start.frame.minY, trash.frame.minY) - history.frame.maxY
        XCTAssertGreaterThanOrEqual(gap, 16, "History must scroll clear of Trash and Start working")
    }

    // MARK: Find

    @MainActor
    func testFindLabelAndDone() {
        let app = launch(environment: ["OpenlistOpenRoute": "lists"])
        app.waitForScreen("screen.lists", timeout: 20)
        app.buttons["#travel"].tap()
        app.waitForScreen("screen.find")
        // Every #travel task is in one list: the header names it once.
        XCTAssertTrue(app.staticTexts["4 tasks in Weekend in Kyoto"].waitForExistence(timeout: 5))
        snap(app, "find")
        app.buttons["find.filter.done"].tap()
        XCTAssertTrue(results(beginningWith: "5 tasks", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Reply to Kasuga about the tatami room"].exists)
        app.buttons["find.filter.done"].tap()
        XCTAssertTrue(results(beginningWith: "4 tasks", in: app).waitForExistence(timeout: 5))
        app.buttons["find.filter.starred"].tap()
        XCTAssertTrue(results(beginningWith: "1 task", in: app).waitForExistence(timeout: 5))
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
        XCTAssertEqual(app.staticTexts["activity.summary"].label, "6-day streak · 81 done in 12 weeks")
        XCTAssertTrue(app.element(beginningWith: "Started Draft Q3 OKRs").exists)
        // The work running at launch is this session's latest step, with Undo.
        XCTAssertTrue(app.buttons["activity.undo"].exists)
        snap(app, "activity")
        let tuesday = XCUIApplication.fixtureDay(22)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", tuesday)).firstMatch.tap()
        XCTAssertTrue(app.staticTexts[tuesday].waitForExistence(timeout: 5))
        XCTAssertTrue(app.element(beginningWith: "Compare Gion vs Arashiyama").exists)
    }

    /// Undo on Activity's newest change takes back this session's latest step.
    @MainActor
    func testActivityUndo() {
        let app = launch()
        let tick = app.buttons["Complete Close out Q2 retro actions"]
        XCTAssertTrue(tick.waitForExistence(timeout: 10))
        tick.tap()
        // After the dwell, the completion is saved and listed.
        sleep(7)
        openActivityFromToday(in: app)
        XCTAssertTrue(app.element(beginningWith: "Completed Close out Q2 retro actions").waitForExistence(timeout: 5))
        snap(app, "activity-undo")
        app.buttons["activity.undo"].tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["activity.undo"])
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed)
        app.buttons["Back to Today"].tap()
        XCTAssertTrue(app.buttons["Complete Close out Q2 retro actions"].waitForExistence(timeout: 5))
    }

    /// Starting work is a step too: Activity lists it with Undo, which stops
    /// it and takes it back out.
    @MainActor
    func testStartingWorkCanBeUndoneFromActivity() {
        let app = launch()
        app.buttons["Write interview feedback for Priya"].tap()
        app.waitForScreen("screen.taskDetail")
        app.buttons["detail.start"].tap()
        app.waitForScreen("screen.working")
        app.buttons["working.close"].tap()
        app.waitForScreenToClose("screen.working")
        app.buttons["Back to Today"].tap()
        app.waitForScreen("screen.today")
        openActivityFromToday(in: app)
        XCTAssertTrue(app.element(beginningWith: "Started Write interview feedback for Priya").waitForExistence(timeout: 5))
        snap(app, "activity-started-undo")
        app.buttons["activity.undo"].tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                             object: app.element(beginningWith: "Started Write interview feedback for Priya"))
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed)
    }

    @MainActor
    func testSettingsAndTrash() {
        let app = launch(environment: ["OpenlistOpenRoute": "settings"])
        app.waitForScreen("screen.settings", timeout: 20)
        XCTAssertTrue(app.buttons["settings.planHours"].label.contains("09–17 · 18–21"))
        snap(app, "settings")
        let haptics = app.switches["settings.haptics"]
        XCTAssertEqual(haptics.value as? String, "1")
        haptics.tap()
        let off = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: app.switches["settings.haptics"])
        XCTAssertEqual(XCTWaiter().wait(for: [off], timeout: 5), .completed, "Haptics turns off")
        app.buttons["Trash"].tap()
        app.waitForScreen("screen.trash")
        XCTAssertTrue(app.staticTexts["3 items"].exists)
        app.buttons["trash.restore"].firstMatch.tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Restored to Q3 planning"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["2 items"].waitForExistence(timeout: 5))
        snap(app, "trash")
        app.buttons["Erase Old packing list draft"].press(forDuration: 1.4)
        XCTAssertTrue(app.staticTexts["1 item"].waitForExistence(timeout: 5))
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
        let lastRow = app.buttons["today.add"]
        XCTAssertTrue(lastRow.waitForExistence(timeout: 10))
        for _ in 0..<3 { app.swipeUp() }
        sleep(1)
        snap(app, "today-scrolled")
        let dock = app.otherElements["Tabs"]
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
        // Let springs and the tray settle.
        usleep(600_000)
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["OPENLIST_SHOTS_DIR"], !folder.isEmpty {
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: url)
        }
    }
}

extension XCUIApplication {
    /// Any element whose label starts with `prefix`: a row read as one, with
    /// its time or detail after the title.
    func element(beginningWith prefix: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }
}
