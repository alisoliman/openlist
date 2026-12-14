//
//  TaskDueMenuUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// A row's date is its own target: it opens the date sheet (`PhoneSwipeDate`),
/// while the rest of the row still opens the task.
final class TaskDueMenuUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testListRowDateOpensTheDateSheetWithoutOpeningTheTask() {
        let app = launch("list:Weekend in Kyoto", screen: "list")
        let title = "Renew passports"
        let due = app.buttons["task.due.\(title)"]
        reveal(due, in: app)
        XCTAssertEqual(due.label, "Date")
        XCTAssertEqual(due.value as? String, "Sat")
        XCTAssertGreaterThanOrEqual(due.frame.height, 44)

        due.tap()
        let sheet = app.screen("dateSheet")
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "The date opens the date sheet")
        XCTAssertEqual(app.staticTexts["dateSheet.current"].label, "Sat 26", "It says when the task is now")
        snapshot(app, "date-sheet-list-open")
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Tomorrow"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.screen("screen.taskDetail").exists, "Changing the date does not open the task")
        XCTAssertEqual(due.value as? String, "Tomorrow")

        // A typed day, read as it's typed, set with Return. The page's
        // toast, still up, stays on the page, not over the sheet's field.
        due.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let undos = app.buttons.matching(identifier: "tray.action").allElementsBoundByIndex
        XCTAssertFalse(undos.contains(where: \.isHittable), "The page's toast isn't drawn on the sheet")
        let field = app.textFields["dateSheet.field"]
        field.tap()
        field.typeText("someday")
        XCTAssertTrue(app.buttons["dateSheet.understood"].waitForExistence(timeout: 5), "It shows what it understood")
        snapshot(app, "date-sheet-typed")
        field.typeText("\n")
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Someday"].waitForExistence(timeout: 5))
        XCTAssertTrue(due.waitForNonExistence(timeout: 5), "Someday has no day to show")
        app.buttons["tray.action"].tap()
        XCTAssertTrue(due.waitForExistence(timeout: 5))
        XCTAssertEqual(due.value as? String, "Tomorrow", "Undo restores the date it had")

        // On the title: the rest of the row still opens the task.
        app.buttons[title].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(app.buttons["detail.when"].label.contains("Tomorrow"))
    }

    @MainActor
    func testTheDeadlineRowPicksADayApartFromWhen() {
        let app = launch("list:Weekend in Kyoto", screen: "list")
        let due = app.buttons["task.due.Renew passports"]
        reveal(due, in: app)
        due.tap()
        let deadline = app.buttons["dateSheet.deadline"]
        XCTAssertTrue(deadline.waitForExistence(timeout: 5))
        XCTAssertTrue(deadline.label.contains("None"))
        // The row turns on (`OneClickDate`'s Deadline mode): the days pick
        // the deadline, and Tonight and Someday step back.
        deadline.tap()
        expect(deadline, selected: true)
        XCTAssertTrue(deadline.label.contains("Pick a day"))
        XCTAssertFalse(app.buttons["dateSheet.tonight"].isEnabled)
        XCTAssertFalse(app.buttons["dateSheet.someday"].isEnabled)
        snapshot(app, "date-sheet-deadline")
        // Tapped again, it's off.
        deadline.tap()
        expect(deadline, selected: false)
        XCTAssertTrue(app.buttons["dateSheet.tonight"].isEnabled)

        // Repeat changes the task with the sheet still up: its toast and
        // Undo are on the sheet, within reach.
        app.buttons["dateSheet.repeat"].tap()
        let daily = app.buttons["Every day"]
        XCTAssertTrue(daily.waitForExistence(timeout: 5))
        daily.tap()
        XCTAssertTrue(app.staticTexts["Repeats every day"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.screen("dateSheet").exists, "The sheet stays up")
        // The page's own tray is under the sheet; the sheet's is in reach.
        let undo = app.buttons.matching(identifier: "tray.action").allElementsBoundByIndex.first(where: \.isHittable)
        XCTAssertNotNil(undo, "Its Undo is on the sheet, not behind it")
        undo?.tap()

        // On, a day of the two weeks sets the deadline and closes.
        app.buttons["dateSheet.deadline"].tap()
        expect(app.buttons["dateSheet.deadline"], selected: true)
        app.buttons["dateSheet.day.5"].tap()
        XCTAssertTrue(app.screen("dateSheet").waitForNonExistence(timeout: 5))
        let toast = app.screen("tray").staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Due '")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 5))

        // The row now shows the deadline. Tapping it edits only that day.
        XCTAssertEqual(due.label, "Deadline")
        due.tap()
        expect(deadline, selected: true)
        XCTAssertEqual(app.staticTexts["dateSheet.current"].label, "Sat 26")
        app.buttons["dateSheet.today"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Due today"].waitForExistence(timeout: 5))
        app.buttons["tray.action"].tap()
        due.tap()
        expect(deadline, selected: true)
        expect(app.buttons["dateSheet.day.5"], selected: true)
        XCTAssertEqual(app.staticTexts["dateSheet.current"].label, "Sat 26")
    }

    /// Tonight dates a task this evening, from the row's long-press menu,
    /// and Today keeps it in a group of its own below the day's.
    @MainActor
    func testTonightMovesATaskToTodaysEvening() {
        let app = launch("today", screen: "today")
        let title = "Ask Mika to water the planters"
        let row = app.buttons[title]
        reveal(row, in: app)
        row.press(forDuration: 1)
        let tonight = app.buttons["lift.tonight"]
        XCTAssertTrue(tonight.waitForExistence(timeout: 5), "The row's menu offers Tonight")
        snapshot(app, "today-row-menu")
        tonight.tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Tonight"].waitForExistence(timeout: 5))
        let group = app.staticTexts["Tonight"].firstMatch
        reveal(group, in: app)
        XCTAssertGreaterThan(row.frame.minY, group.frame.minY, "The task moved under Tonight")
        snapshot(app, "today-tonight")
    }

    /// The task page's date and deadline open the date sheet as a row's
    /// date does: a tile sets the day and the chip rolls to it, Tonight
    /// plans the evening, Someday takes the day off with Undo, and the
    /// deadline opens it with its Deadline row on, where a day of the two
    /// weeks or one typed sets it, a time typed doesn't, and × takes it off.
    @MainActor
    func testTheTaskPageSetsItsDateAndDeadlineInTheDateSheet() {
        let app = launch("task:Fix the dripping bathroom tap", screen: "taskDetail")
        let when = app.buttons["detail.when"]
        let sheet = app.screen("dateSheet")
        XCTAssertTrue(when.waitForExistence(timeout: 5))
        XCTAssertTrue(when.label.contains("Yesterday"))
        when.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "The page's date opens the date sheet")
        XCTAssertEqual(app.staticTexts["dateSheet.current"].label, "Yesterday")
        XCTAssertTrue(app.buttons["dateSheet.day.13"].exists, "Two weeks of days")
        snapshot(app, "task-date-sheet")
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "One tap sets it and closes")
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Tomorrow"].waitForExistence(timeout: 5))
        XCTAssertTrue(when.label.contains("Tomorrow"))

        when.tap()
        XCTAssertTrue(app.buttons["dateSheet.tonight"].waitForExistence(timeout: 5))
        app.buttons["dateSheet.tonight"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Tonight"].waitForExistence(timeout: 5))
        XCTAssertTrue(when.label.contains("Tonight"))

        // Someday takes the day off ("Someday replaces No date"); Undo puts
        // it back.
        when.tap()
        let someday = app.buttons["dateSheet.someday"]
        XCTAssertTrue(someday.waitForExistence(timeout: 5))
        someday.tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Someday"].waitForExistence(timeout: 5))
        XCTAssertTrue(when.label.contains("Someday"))
        app.buttons.matching(identifier: "tray.action").firstMatch.tap()
        let tonight = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Tonight'"), object: when)
        XCTAssertEqual(XCTWaiter().wait(for: [tonight], timeout: 5), .completed, "Undo brings Tonight back")

        // "none" typed takes the day off altogether; Undo puts it back.
        when.tap()
        let field = app.textFields["dateSheet.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("none")
        XCTAssertTrue(app.buttons["dateSheet.understood"].waitForExistence(timeout: 5), "It reads none as no date")
        field.typeText("\n")
        XCTAssertTrue(app.screen("tray").staticTexts["Date cleared"].waitForExistence(timeout: 5))
        XCTAssertTrue(when.label.contains("None"))
        app.buttons.matching(identifier: "tray.action").firstMatch.tap()
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Tonight'"),
                                                                        object: when)], timeout: 5), .completed)

        // The + menu's Deadline opens the sheet with its Deadline row on: a
        // week on (30 September) sets it and closes.
        app.pickFromMenu("detail.add", "Deadline")
        let row = app.buttons["dateSheet.deadline"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        expect(row, selected: true)
        snapshot(app, "task-deadline-mode")
        app.buttons["dateSheet.day.7"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "A day sets the deadline")
        let deadline = app.buttons["detail.deadline"]
        XCTAssertTrue(deadline.waitForExistence(timeout: 5))
        let due = XCUIApplication.fixtureDeadlineDay(month: 9, day: 30)
        XCTAssertTrue(deadline.label.contains(due), "\(deadline.label) names \(due)")

        // The deadline's chip opens it on, its day chosen: tapped again,
        // it's kept, and the sheet closes.
        deadline.tap()
        let chosen = app.buttons["dateSheet.day.7"]
        XCTAssertTrue(chosen.waitForExistence(timeout: 5))
        XCTAssertTrue(chosen.isSelected)
        chosen.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "The chosen day, tapped again, sets it")
        XCTAssertTrue(deadline.label.contains(due))

        // A day past the two weeks, typed, the Deadline row still on over
        // the box. A time isn't a whole day, so it isn't one.
        deadline.tap()
        let box = app.textFields["dateSheet.field"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        box.tap()
        XCTAssertEqual(box.placeholderValue, "Type a deadline")
        expect(row, selected: true)
        box.typeText("fri 3pm")
        XCTAssertTrue(app.staticTexts["A deadline is a whole day: try “fri” or “14 dec”"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["dateSheet.understood"].exists)
        box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7))
        box.typeText("24 dec")
        XCTAssertTrue(app.buttons["dateSheet.understood"].waitForExistence(timeout: 5))
        box.typeText("\n")
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        let far = XCUIApplication.fixtureDeadlineDay(month: 12, day: 24)
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", far), object: deadline)
        XCTAssertEqual(XCTWaiter().wait(for: [typed], timeout: 5), .completed, "\(deadline.label) names \(far)")

        // Off, its row offers × to take the deadline off.
        deadline.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        expect(row, selected: false)
        let none = app.buttons["dateSheet.clearDeadline"]
        XCTAssertTrue(none.waitForExistence(timeout: 5))
        none.tap()
        XCTAssertTrue(deadline.waitForNonExistence(timeout: 5), "No deadline takes the chip away")
    }

    /// One by one walks yesterday's leftovers in the date sheet, "1 of 3"
    /// over each: swiped away or a day picked, each step closes and the
    /// next comes up, once.
    @MainActor
    func testTheMorningWalkGoesOnHoweverAStepCloses() {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "today", "OpenlistMorning": "1"])
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        let oneByOne = app.buttons["morning.oneByOne"]
        XCTAssertTrue(oneByOne.waitForExistence(timeout: 10), "The morning card offers One by one")
        oneByOne.tap()
        let sheet = app.screen("dateSheet")
        let step = app.staticTexts["dateSheet.step"]
        func expectStep(_ label: String) {
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label == %@", label),
                                                  object: step)
            XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 8), .completed, "Step \(label)")
        }
        expectStep("1 of 3")
        snapshot(app, "morning-walk")
        // Swiped away: left as it was, and the next comes up.
        let top = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 10))
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 600)))
        expectStep("2 of 3")
        // A day picked: set, and the next comes up.
        app.buttons["dateSheet.today"].tap()
        expectStep("3 of 3")
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        sleep(2)
        XCTAssertFalse(sheet.exists, "The walk ends after the last")
    }

    /// Moving a repeating task from the date sheet asks how
    /// (`PhoneRepeatMove`) in the sheet's place, the page never showing
    /// through, and Just this time moves it once the sheet has gone.
    @MainActor
    func testMovingARepeatingTaskFromTheDateSheetAsksFirst() {
        let app = launch("today", screen: "today")
        let title = "Ask Mika to water the planters"
        let row = app.screen("task.swipe.\(title)")
        reveal(row, in: app)
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        let sheet = app.screen("dateSheet")
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        app.buttons["dateSheet.tomorrow"].tap()
        let once = app.buttons["repeatMove.once"]
        XCTAssertTrue(once.waitForExistence(timeout: 2), "Moving one occurrence asks how, straight away")
        XCTAssertFalse(app.dock("capture").isHittable, "In the sheet's place: the page doesn't show through")
        snapshot(app, "repeat-move-from-date-sheet")
        // Cancel leaves it where it was.
        app.buttons["repeatMove.cancel"].tap()
        XCTAssertTrue(app.screen("sheet.repeatMove").waitForNonExistence(timeout: 5))
        start.press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(once.waitForExistence(timeout: 2))
        once.tap()
        let moved = app.screen("tray").staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@",
                                                                        "Moved “\(title)”", "just this time"))
        XCTAssertTrue(moved.firstMatch.waitForExistence(timeout: 5))
        let due = app.buttons["task.due.\(title)"]
        if due.waitForExistence(timeout: 3) {
            XCTAssertEqual(due.value as? String, "Tomorrow")
        } else {
            XCTAssertTrue(row.waitForNonExistence(timeout: 5), "It leaves Today for tomorrow")
        }
    }

    @MainActor
    private func expect(_ element: XCUIElement, selected: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let state = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == %@", NSNumber(value: selected)),
                                              object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [state], timeout: 5), .completed, "\(element) selected: \(selected)",
                       file: file, line: line)
    }

    @MainActor
    private func launch(_ route: String, screen: String) -> XCUIApplication {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": route])
        app.launch()
        app.waitForScreen("screen.\(screen)", timeout: 45)
        return app
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing \(element)")
        for _ in 0..<8 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }

    @MainActor
    private func snapshot(_ app: XCUIApplication, _ name: String) {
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
