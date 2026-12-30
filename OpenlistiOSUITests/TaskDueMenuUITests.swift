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
        XCTAssertEqual(app.buttons["dateSheet.when"].value as? String, "Sat 26", "It says when the task is now")
        reviewShot(app, "date-sheet-list-open")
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
        reviewShot(app, "date-sheet-typed")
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
        XCTAssertEqual(deadline.value as? String, "None")
        // Only valid whole-day choices remain in Deadline mode.
        deadline.tap()
        expect(deadline, selected: true)
        XCTAssertTrue(app.buttons["dateSheet.nextWeek"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["dateSheet.tonight"].exists)
        XCTAssertFalse(app.buttons["dateSheet.someday"].exists)
        XCTAssertFalse(app.buttons["dateSheet.time"].exists)
        reviewShot(app, "date-sheet-deadline")
        app.buttons["dateSheet.when"].tap()
        expect(deadline, selected: false)
        XCTAssertTrue(app.buttons["dateSheet.tonight"].waitForExistence(timeout: 5))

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

        // A calendar day sets the deadline and closes.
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
        XCTAssertEqual(app.buttons["dateSheet.when"].value as? String, "Sat 26")
        app.buttons["dateSheet.today"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Due today"].waitForExistence(timeout: 5))
        app.buttons["tray.action"].tap()
        due.tap()
        expect(deadline, selected: true)
        expect(app.buttons["dateSheet.day.5"], selected: true)
        XCTAssertEqual(app.buttons["dateSheet.when"].value as? String, "Sat 26")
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
        reviewShot(app, "today-row-menu")
        tonight.tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Tonight"].waitForExistence(timeout: 5))
        let group = app.staticTexts["Tonight"].firstMatch
        reveal(group, in: app)
        XCTAssertGreaterThan(row.frame.minY, group.frame.minY, "The task moved under Tonight")
        reviewShot(app, "today-tonight")
    }

    /// The task page's date and deadline open the date sheet as a row's
    /// date does: a tile sets the day and the chip rolls to it, Tonight
    /// plans the evening, Someday takes the day off with Undo, and the
    /// deadline opens in Deadline mode, where only whole days are valid.
    @MainActor
    func testTheTaskPageSetsItsDateAndDeadlineInTheDateSheet() {
        let app = launch("task:Fix the dripping bathroom tap", screen: "taskDetail")
        let when = app.buttons["detail.when"]
        let sheet = app.screen("dateSheet")
        XCTAssertTrue(when.waitForExistence(timeout: 5))
        XCTAssertTrue(when.label.contains("Yesterday"))
        when.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "The page's date opens the date sheet")
        XCTAssertEqual(app.buttons["dateSheet.when"].value as? String, "Yesterday")
        XCTAssertTrue(app.buttons["dateSheet.month"].exists, "The calendar names the month")
        reviewShot(app, "task-date-sheet")
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "One tap sets it and closes")
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Tomorrow"].waitForExistence(timeout: 5))
        XCTAssertTrue(when.label.contains("Tomorrow"))

        when.tap()
        XCTAssertTrue(app.buttons["dateSheet.tonight"].waitForExistence(timeout: 5))
        expect(app.buttons["dateSheet.tomorrow"], selected: true)
        app.buttons["dateSheet.tonight"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Moved to Tonight"].waitForExistence(timeout: 5))
        XCTAssertTrue(when.label.contains("Tonight"))

        // Someday takes the day off ("Someday replaces No date"); Undo puts
        // it back.
        when.tap()
        let someday = app.buttons["dateSheet.someday"]
        XCTAssertTrue(someday.waitForExistence(timeout: 5))
        expect(app.buttons["dateSheet.tonight"], selected: true)
        expect(app.buttons["dateSheet.today"], selected: false)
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

        // The + menu opens the Deadline tab. Pick a week ahead (30 September).
        app.pickFromMenu("detail.add", "Deadline")
        let row = app.buttons["dateSheet.deadline"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        expect(row, selected: true)
        reviewShot(app, "task-deadline-mode")
        app.buttons["dateSheet.day.7"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "A day sets the deadline")
        let deadline = app.buttons["detail.deadline"]
        XCTAssertTrue(deadline.waitForExistence(timeout: 5))
        let due = XCUIApplication.fixtureDayMonth(month: 9, day: 30)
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

        // A distant day typed with Deadline still selected over
        // the box. A time isn't a whole day, so it isn't one.
        deadline.tap()
        let box = app.textFields["dateSheet.field"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        box.tap()
        XCTAssertEqual(box.placeholderValue, "Type a deadline")
        expect(row, selected: true)
        box.typeText("fri 3pm")
        XCTAssertTrue(app.staticTexts["A deadline is a whole day. Try “Fri” or “14 Dec”."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["dateSheet.understood"].exists)
        box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7))
        box.typeText("24 dec")
        XCTAssertTrue(app.buttons["dateSheet.understood"].waitForExistence(timeout: 5))
        box.typeText("\n")
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        let far = XCUIApplication.fixtureDayMonth(month: 12, day: 24)
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", far), object: deadline)
        XCTAssertEqual(XCTWaiter().wait(for: [typed], timeout: 5), .completed, "\(deadline.label) names \(far)")

        // Clear only the active property, even if the date is months away.
        deadline.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        expect(row, selected: true)
        XCTAssertTrue(app.buttons["dateSheet.day.92"].isSelected)
        let none = app.buttons["dateSheet.clearDeadline"]
        XCTAssertTrue(none.waitForExistence(timeout: 5))
        none.tap()
        XCTAssertTrue(deadline.waitForNonExistence(timeout: 5), "No deadline takes the chip away")
    }

    @MainActor
    func testTaskChipMenusClearDateAndDeadlineIndependently() {
        let app = launch("task:Fix the dripping bathroom tap", screen: "taskDetail")
        let when = app.buttons["detail.when"]
        XCTAssertTrue(when.waitForExistence(timeout: 5))
        let original = when.label
        app.pickFromMenu("detail.add", "Deadline")
        let tomorrow = app.buttons["dateSheet.tomorrow"]
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 5))
        tomorrow.tap()
        let deadline = app.buttons["detail.deadline"]
        XCTAssertTrue(deadline.waitForExistence(timeout: 5))
        let due = deadline.label
        deadline.tap()
        expect(tomorrow, selected: true)
        app.buttons["dateSheet.when"].tap()
        expect(tomorrow, selected: false)
        app.buttons["dateSheet.deadline"].tap()
        expect(tomorrow, selected: true)
        tomorrow.tap()
        XCTAssertTrue(app.screen("dateSheet").waitForNonExistence(timeout: 5))

        when.press(forDuration: 1)
        app.buttons["Clear date"].tap()
        XCTAssertTrue(app.detailHasNoDueDate)
        XCTAssertEqual(deadline.label, due)
        app.buttons.matching(identifier: "tray.action").firstMatch.tap()
        XCTAssertTrue(when.wait(for: \.label, toEqual: original, timeout: 5))
        deadline.press(forDuration: 1)
        app.buttons["Clear deadline"].tap()
        XCTAssertTrue(deadline.waitForNonExistence(timeout: 5))
        XCTAssertEqual(when.label, original)
        app.buttons.matching(identifier: "tray.action").firstMatch.tap()
        XCTAssertTrue(deadline.wait(for: \.label, toEqual: due, timeout: 5))
    }

    @MainActor
    func testPlanAtTimeUsesTaskCalendar() {
        let app = launch("task:Fix the dripping bathroom tap", screen: "taskDetail")
        app.buttons["detail.more"].tap()
        app.buttons["Plan at a time…"].tap()
        let month = app.buttons["dateSheet.month"]
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["dateSheet.previous"].isEnabled)
        XCTAssertFalse(app.buttons["dateSheet.day.-1"].isEnabled)
        XCTAssertTrue(app.buttons["dateSheet.day.0"].isSelected)
        let tomorrow = app.buttons["dateSheet.day.1"]
        tomorrow.tap()
        XCTAssertTrue(tomorrow.isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["dateSheet.clock"].exists)
        reviewShot(app, "plan-at-time")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(month.waitForNonExistence(timeout: 5))
    }

    /// Browsing the year is inert. The first date chosen saves the month
    /// and day together, and clearing it is reversible.
    @MainActor
    func testCalendarJumpAndClear() {
        let app = launch("task:Fix the dripping bathroom tap", screen: "taskDetail")
        let when = app.buttons["detail.when"]
        when.tap()
        let month = app.buttons["dateSheet.month"]
        XCTAssertTrue(month.waitForExistence(timeout: 5))
        let back = app.buttons["dateSheet.return"]
        XCTAssertFalse(back.exists)
        app.buttons["dateSheet.previous"].tap()
        XCTAssertTrue(app.buttons["dateSheet.day.-40"].waitForExistence(timeout: 5))
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        expect(app.buttons["dateSheet.day.-1"], selected: true)
        XCTAssertEqual(app.buttons["dateSheet.when"].value as? String, "Yesterday")
        app.buttons["dateSheet.previous"].tap()
        XCTAssertTrue(app.buttons["dateSheet.day.-40"].waitForExistence(timeout: 5))
        month.tap()
        let december = app.buttons["dateSheet.month.12"]
        XCTAssertTrue(december.waitForExistence(timeout: 5))
        december.tap()
        let target = app.buttons["dateSheet.day.92"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        app.buttons["dateSheet.time"].tap()
        XCTAssertTrue(target.exists, "Opening the clock keeps December on screen")
        app.buttons["dateSheet.cancelTime"].tap()
        XCTAssertTrue(target.exists, "Cancelling the clock leaves the calendar where it was")
        XCTAssertEqual(app.buttons["dateSheet.when"].value as? String, "Yesterday")
        target.tap()
        XCTAssertTrue(app.screen("dateSheet").waitForNonExistence(timeout: 5))
        let picked = "Date, \(XCUIApplication.fixtureDayMonth(month: 12, day: 24))"
        XCTAssertTrue(when.wait(for: \.label, toEqual: picked, timeout: 5), when.label)
        when.tap()
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertTrue(target.isSelected)
        app.buttons["dateSheet.clearDate"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Date cleared"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.detailHasNoDueDate, "The task itself has no date before Undo")
        app.buttons.matching(identifier: "tray.action").firstMatch.tap()
        XCTAssertTrue(when.wait(for: \.label, toEqual: picked, timeout: 5), "Undo restores the day and month")
    }

    @MainActor
    func testChooseTimeAndDayInOneEdit() {
        let app = launch("task:Fix the dripping bathroom tap", screen: "taskDetail")
        let when = app.buttons["detail.when"]
        when.tap()
        let time = app.buttons["dateSheet.time"]
        XCTAssertTrue(time.waitForExistence(timeout: 5))
        time.tap()
        let target = app.buttons["dateSheet.day.1"]
        target.tap()
        let set = app.buttons["dateSheet.setTime"]
        XCTAssertTrue(set.waitForExistence(timeout: 5))
        XCTAssertTrue(set.label.contains("Tomorrow"), set.label)
        reviewShot(app, "date-sheet-time")
        app.buttons["dateSheet.cancelTime"].tap()
        XCTAssertTrue(app.buttons["dateSheet.day.-1"].isSelected, "Cancel leaves the saved day alone")
        time.tap()
        target.tap()
        set.tap()
        XCTAssertTrue(app.screen("dateSheet").waitForNonExistence(timeout: 5))
        XCTAssertTrue(when.label.contains("Tomorrow"), when.label)
        when.tap()
        time.tap()
        app.buttons["dateSheet.removeTime"].tap()
        XCTAssertTrue(app.screen("dateSheet").waitForNonExistence(timeout: 5))
        XCTAssertTrue(when.label.contains("Tomorrow"), "Removing the time keeps its day")
        when.tap()
        XCTAssertEqual(time.label, "Add time")
    }

    @MainActor
    func testCalendarAtAccessibilitySize() {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "task:Fix the dripping bathroom tap"])
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        app.waitForScreen("screen.taskDetail", timeout: 45)
        let when = app.buttons["detail.when"]
        reveal(when, in: app)
        when.tap()
        let sheet = app.screen("dateSheet")
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let month = app.buttons["dateSheet.month"]
        for _ in 0..<6 where !month.isHittable { app.swipeUp() }
        XCTAssertTrue(month.isHittable)
        for control in [month, app.buttons["dateSheet.previous"], app.buttons["dateSheet.next"]] {
            XCTAssertGreaterThanOrEqual(control.frame.minX, app.frame.minX)
            XCTAssertLessThanOrEqual(control.frame.maxX, app.frame.maxX)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
        }
        let first = app.buttons["dateSheet.day.-22"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(first.frame.height, 60, "The calendar respects the accessibility text size")
        reviewShot(app, "date-sheet-accessibility")
        first.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        let picked = "Date, \(XCUIApplication.fixtureDayMonth(month: 9, day: 1))"
        XCTAssertTrue(when.wait(for: \.label, toEqual: picked, timeout: 5), when.label)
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
        reviewShot(app, "morning-walk")
        // Swiped away: left as it was, and the next comes up.
        let top = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 10))
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 600)))
        expectStep("2 of 3")
        // A day picked: set, and the next comes up.
        app.buttons["dateSheet.today"].tap()
        expectStep("3 of 3")
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        // The sheet closes between steps too. It must not present a fourth.
        XCTAssertFalse(sheet.waitForExistence(timeout: 2), "The walk ends after the last")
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
        reviewShot(app, "repeat-move-from-date-sheet")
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
}
