//
//  TaskSwipeUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// Exercises the actual drags and saved results, so gesture recognition,
/// row buttons, undo and the settings chosen by a person are tested together:
/// swiping right opens the date sheet (`PhoneSwipeDate`), left selects
/// (`PhoneSelect`), and the select bar acts on every task picked.
final class TaskSwipeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testSwipeRightOpensTheDateSheetAndATileMovesTheTask() {
        let app = launch("list:Reading")
        let title = "Start Piranesi"
        drag(row(title, in: app), from: 0.22, to: 0.9)
        let sheet = app.screen("dateSheet")
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "Swiping right opens the date sheet")
        XCTAssertTrue(app.buttons["dateSheet.today"].exists)
        XCTAssertTrue(app.buttons["dateSheet.tonight"].exists)
        XCTAssertTrue(app.buttons["dateSheet.someday"].exists)
        XCTAssertTrue(app.buttons["dateSheet.month"].exists, "Month navigation")
        XCTAssertTrue(app.buttons["dateSheet.deadline"].exists)
        reviewShot(app, "swipe-right-date-sheet")
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Tomorrow"].waitForExistence(timeout: 5))
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "One tap sets it and closes")
        let due = app.buttons["task.due.\(title)"]
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Tomorrow")
        app.buttons["tray.action"].tap()
        XCTAssertTrue(due.waitForNonExistence(timeout: 5), "Undo takes the date back off")
    }

    @MainActor
    func testInboxSwipeToSomedayKeepsTheCaptureAndUndoRestoresMove() {
        let app = launch("inbox")
        let title = "Send Jun the photos from Nara"
        let move = app.buttons["Move \(title) to a list"]
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        drag(row(title, in: app), from: 0.22, to: 0.9)
        let someday = app.buttons["dateSheet.someday"]
        XCTAssertTrue(someday.waitForExistence(timeout: 5))
        someday.tap()
        let due = app.buttons["task.due.\(title)"]
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Someday")
        XCTAssertFalse(move.exists)
        XCTAssertTrue(app.waitForInboxToFile(6), "Changing when leaves the task in its original list")
        app.buttons["tray.action"].tap()
        XCTAssertTrue(move.waitForExistence(timeout: 5))
        XCTAssertFalse(due.exists)
    }

    @MainActor
    func testAShortSwipeSpringsBackWithoutActing() {
        let app = launch("list:Reading")
        let task = row("Start Piranesi", in: app)
        drag(task, from: 0.3, to: 0.42)
        XCTAssertFalse(app.screen("dateSheet").waitForExistence(timeout: 2), "Short of the threshold nothing opens")
        drag(task, from: 0.6, to: 0.48)
        XCTAssertFalse(app.staticTexts["select.count"].waitForExistence(timeout: 2), "Nor does selection begin")
        XCTAssertTrue(app.buttons["Complete Start Piranesi"].isHittable)
    }

    @MainActor
    func testSelectingAnOpenTaskInListsAtLargeTextSizes() {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "lists"])
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        app.waitForScreen("screen.lists", timeout: 45)
        let tasks = app.buttons["lists.tasks"]
        tasks.tap()
        let first = row("Renew passports", in: app)
        XCTAssertTrue(app.buttons["Weekend in Kyoto"].firstMatch.isHittable)
        XCTAssertLessThan(first.frame.midY, app.dock("capture").frame.minY)
        reviewShot(app, "lists-tasks-large")
        drag(first, from: 0.8, to: 0.1)
        XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
        XCTAssertFalse(tasks.exists, "The selection bar takes the place of the view switch")
        app.buttons["select.done"].firstMatch.tap()
        XCTAssertTrue(tasks.waitForExistence(timeout: 5))
        XCTAssertTrue(tasks.isSelected)
    }

    @MainActor
    func testSwipeLeftSelectsAndTheBarActsOnEveryTaskPicked() {
        let app = launch("list:Reading")
        let count = app.staticTexts["select.count"]
        // The header can switch even if the tab view keeps the old dock.
        // Check the actual actions on entry and after cancelling in place.
        for attempt in 1...3 {
            drag(row("Start Piranesi", in: app), from: 0.8, to: 0.1)
            XCTAssertTrue(count.waitForExistence(timeout: 5), "Swiping left selects")
            XCTAssertEqual(count.label, "1 selected")
            XCTAssertTrue(app.dock("today").waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.buttons["select.Change date"].wait(for: \.isHittable, toEqual: true, timeout: 5),
                          "The bar offers actions on the task selected by the swipe")
            if attempt < 3 {
                app.buttons["select.done"].firstMatch.tap()
                XCTAssertTrue(app.dock("today").wait(for: \.isHittable, toEqual: true, timeout: 5))
                XCTAssertTrue(count.waitForNonExistence(timeout: 5))
            }
        }
        app.buttons["Finish The Overstory"].tap()
        XCTAssertTrue(app.staticTexts["2 selected"].waitForExistence(timeout: 5), "A tap picks another")
        XCTAssertFalse(app.screen("screen.taskDetail").exists, "Selecting, a tap doesn't open the task")
        reviewShot(app, "swipe-left-selection")
        app.buttons["select.Flag"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Flagged 2 tasks"].waitForExistence(timeout: 5))
        XCTAssertTrue(count.waitForNonExistence(timeout: 5), "Acting ends the selection")
        XCTAssertTrue(app.buttons["dock.today"].waitForExistence(timeout: 5), "The dock comes back")
        app.buttons["tray.action"].tap()
    }

    @MainActor
    func testDraggingDownTheRightEdgeSelectsRowByRow() {
        let app = launch("list:Weekend in Kyoto")
        let first = row("Renew passports", in: app)
        drag(first, from: 0.8, to: 0.1)
        XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
        let window = app.windows.firstMatch
        let top = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: window.frame.width - 18, dy: first.frame.midY + first.frame.height))
        top.press(forDuration: 0.1, thenDragTo: top.withOffset(CGVector(dx: 0, dy: first.frame.height * 2.2)))
        let picked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH '3 selected' OR label BEGINSWITH '4 selected'"),
                                               object: app.staticTexts["select.count"])
        XCTAssertEqual(XCTWaiter().wait(for: [picked], timeout: 5), .completed, "Every row the finger passed is picked")
        reviewShot(app, "select-right-edge")
        app.buttons["select.done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["select.count"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testSwipeSettingsChangeWhatEachSideDoes() {
        let app = launch("settings")
        app.openSwipeSettings()
        let right = app.buttons["settings.swipe.right"], left = app.buttons["settings.swipe.left"]
        reveal(left, in: app)
        XCTAssertTrue(right.label.contains("Date"))
        XCTAssertTrue(left.label.contains("Select"))
        right.tap()
        pick("Flag", in: app)
        left.tap()
        pick("Trash", in: app)
        reviewShot(app, "swipe-settings-configured")

        app.launch()
        app.waitForScreen("screen.settings", timeout: 30)
        let summary = app.buttons["settings.swipes"].value as? String ?? ""
        XCTAssertTrue(summary.contains("Swipe right on a task to flag or unflag it"))
        XCTAssertTrue(summary.contains("Swipe left on a task to move it to Trash"))
        app.openSwipeSettings()
        reveal(app.buttons["settings.swipe.left"], in: app)
        XCTAssertTrue(app.buttons["settings.swipe.right"].label.contains("Flag"), "The choice survives a relaunch")
        XCTAssertTrue(app.buttons["settings.swipe.left"].label.contains("Trash"))

        app.launchEnvironment["OpenlistOpenRoute"] = "list:Reading"
        app.launch()
        app.waitForScreen("screen.list", timeout: 30)
        let title = "Start Piranesi"
        drag(row(title, in: app), from: 0.22, to: 0.9)
        XCTAssertTrue(app.screen("tray").staticTexts["Flagged “\(title)”"].waitForExistence(timeout: 5))
        app.buttons["tray.action"].tap()
        drag(row(title, in: app), from: 0.8, to: 0.1)
        XCTAssertTrue(app.screen("tray").staticTexts["Moved “\(title)” to Trash"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[title].waitForNonExistence(timeout: 5))
        app.buttons["tray.action"].tap()
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5))
    }

    /// The open menu's choice, not Settings' own row of that name.
    @MainActor
    private func pick(_ choice: String, in app: XCUIApplication) {
        let items = app.buttons.matching(NSPredicate(format: "label == %@ AND NOT (identifier BEGINSWITH 'settings.')", choice))
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 5))
        (items.allElementsBoundByIndex.last(where: \.isHittable) ?? items.firstMatch).tap()
    }

    @MainActor
    func testHoldingARowLiftsItWithItsMenu() {
        let app = launch("list:Reading")
        let title = "Start Piranesi"
        app.buttons[title].press(forDuration: 1)
        let lift = app.screen("lift")
        XCTAssertTrue(lift.waitForExistence(timeout: 5), "The row lifts with its menu")
        for item in ["lift.today", "lift.tonight", "lift.tmrw", "lift.more", "lift.Move to list…", "lift.Flag",
                     "lift.Start focus", "lift.Move to Trash"] {
            XCTAssertTrue(app.buttons[item].exists, "The menu offers \(item)")
        }
        XCTAssertFalse(app.screen("screen.taskDetail").exists, "The finger lifting doesn't open the task")
        XCTAssertEqual(app.buttons["lift.more"].label, "More dates")
        reviewShot(app, "long-press-menu")
        app.buttons["lift.Flag"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Flagged “\(title)”"].waitForExistence(timeout: 5))
        XCTAssertTrue(lift.waitForNonExistence(timeout: 5))
        app.buttons[title].press(forDuration: 1)
        XCTAssertTrue(app.buttons["lift.more"].waitForExistence(timeout: 5))
        app.buttons["lift.more"].tap()
        XCTAssertTrue(app.screen("dateSheet").waitForExistence(timeout: 5), "More opens the date sheet")
    }

    @MainActor
    func testLiftingALowerRowKeepsItsCentreAndHandsOffToDates() {
        for reduced in [false, true] {
            let app = launch("today", reducesMotion: reduced)
            let title = "Order new water filters"
            let task = app.buttons[title]
            reveal(task, in: app)
            let centre = row(title, in: app).frame.midY
            task.press(forDuration: 0.7)
            let lifted = app.screen("lift.row")
            XCTAssertTrue(lifted.waitForExistence(timeout: 5))
            XCTAssertEqual(lifted.frame.midY, centre, accuracy: 3, "Scaling must leave the row under the finger")
            let more = app.buttons["lift.more"]
            XCTAssertLessThan(more.frame.maxY, lifted.frame.minY)
            reviewShot(app, reduced ? "lift-above-reduced" : "lift-above")
            more.tap()
            XCTAssertTrue(app.screen("dateSheet").waitForExistence(timeout: 5))
            XCTAssertFalse(lifted.exists)
            XCTAssertTrue(app.buttons["dateSheet.month"].isHittable)
        }
    }

    @MainActor
    func testDroppingThePlusOutsideTheListRestoresTheDock() {
        let app = launch("today")
        let plus = app.dock("capture")
        let header = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        plus.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.7, thenDragTo: header, withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.dock("today").wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.screen("dock.dragHint").exists)
        XCTAssertFalse(app.screen("screen.capture").exists)
        plus.tap()
        app.waitForScreen("screen.capture")
    }

    @MainActor
    func testDraggingThePlusUpAListAddsAtTheGap() {
        let app = launch("list:Weekend in Kyoto")
        let before = app.buttons["Renew passports"]
        let after = app.buttons["Book the ryokan"]
        XCTAssertTrue(before.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(after.isHittable)
        // Cross several rows before holding between the first two. As the
        // gap opens the finger stays still and the row below moves away.
        let gap = before.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 1))
        app.dock("capture").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.7, thenDragTo: gap, withVelocity: .slow, thenHoldForDuration: 0.35)
        let capture = app.waitForScreen("screen.capture")
        let title = "Confirm travel dates"
        app.type(title, into: capture.textViews["capture.field"])
        capture.buttons["capture.add"].tap()
        app.waitForScreenToClose("screen.capture")
        let inserted = app.buttons[title]
        XCTAssertTrue(inserted.waitForExistence(timeout: 5))
        XCTAssertLessThan(before.frame.midY, inserted.frame.midY)
        XCTAssertLessThan(inserted.frame.midY, after.frame.midY)
    }

    @MainActor
    func testDraggingThePlusOntoTheDockTargetsInboxFromAList() {
        let app = launch("list:Weekend in Kyoto")
        // The Inbox target takes the leading end of the dock while the
        // same lifted + continues tracking the finger.
        let centre = CGVector(dx: 0.5, dy: 0.5)
        let destination = app.dock("today").coordinate(withNormalizedOffset: centre)
        app.dock("capture").coordinate(withNormalizedOffset: centre)
            .press(forDuration: 0.7, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0.35)
        let capture = app.waitForScreen("screen.capture")
        XCTAssertEqual(capture.buttons["capture.list"].value as? String, "Inbox")
        let title = "Check the post"
        app.type(title, into: capture.textViews["capture.field"])
        capture.buttons["capture.add"].tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertFalse(app.buttons[title].exists)
        app.openInbox()
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDroppingThePlusBetweenTasksOpensCaptureWithReducedMotion() {
        let app = launch("today", reducesMotion: true)
        let row = app.buttons["Close out Q2 retro actions"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let gap = row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1))
        app.dock("capture").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.7, thenDragTo: gap, withVelocity: .slow, thenHoldForDuration: 0.2)
        let capture = app.waitForScreen("screen.capture")
        let title = "Collect the meeting notes"
        app.type(title, into: capture.textViews["capture.field"])
        capture.buttons["capture.add"].tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5))
        XCTAssertTrue(app.dock("capture").wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.screen("dock.dragHint").exists)
    }

    /// The lifted row's menu does what it says, each with Undo where it
    /// changes the task: a tile, Copy link, Move to list…, Move to Trash,
    /// and Start focus.
    @MainActor
    func testTheLiftedRowsMenuActs() {
        let app = launch("list:Reading")
        let title = "Start Piranesi"
        func hold() {
            app.buttons[title].press(forDuration: 1)
            XCTAssertTrue(app.screen("lift").waitForExistence(timeout: 5))
        }
        hold()
        app.buttons["lift.tmrw"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Tomorrow"].waitForExistence(timeout: 5))
        app.buttons["tray.action"].tap()
        XCTAssertTrue(app.buttons["task.due.\(title)"].waitForNonExistence(timeout: 5), "Undo takes the day back off")

        hold()
        if app.buttons["lift.Copy link"].exists {
            app.buttons["lift.Copy link"].tap()
            XCTAssertTrue(app.screen("tray").staticTexts["Copied a link to “\(title)”"].waitForExistence(timeout: 5))
            hold()
        }
        app.buttons["lift.Move to list…"].tap()
        let picker = app.waitForScreen("screen.listPicker")
        let kyoto = picker.buttons["Weekend in Kyoto"]
        XCTAssertTrue(kyoto.waitForExistence(timeout: 5))
        kyoto.tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved “\(title)” to Weekend in Kyoto"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[title].waitForNonExistence(timeout: 5))
        app.buttons["tray.action"].tap()
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5), "Undo brings it back")

        hold()
        app.buttons["lift.Move to Trash"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved “\(title)” to Trash"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[title].waitForNonExistence(timeout: 5))
        app.buttons["tray.action"].tap()
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5))

        hold()
        app.buttons["lift.Start focus"].tap()
        app.waitForScreen("screen.working", timeout: 20)
    }

    @MainActor
    private func launch(_ route: String, reducesMotion: Bool = false) -> XCUIApplication {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": route])
        if reducesMotion { app.launchArguments += ["-settings.reducesMotion", "YES"] }
        app.launch()
        let screen = route.hasPrefix("list:") ? "list" : route
        app.waitForScreen("screen.\(screen)", timeout: 45)
        return app
    }

    @MainActor
    private func row(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let element = app.screen("task.swipe.\(title)")
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing swipe row for \(title)")
        return element
    }

    @MainActor
    private func drag(_ row: XCUIElement, from: CGFloat, to: CGFloat) {
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }
}
