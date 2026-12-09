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

        // A typed day, read as it's typed, set with Return.
        due.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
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
        deadline.tap()
        XCTAssertTrue(app.datePickers["dateSheet.deadlineDay"].waitForExistence(timeout: 5), "It opens a day picker")
        snapshot(app, "date-sheet-deadline")
        app.buttons["Back"].tap()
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

        // Set takes the day already shown.
        app.buttons["dateSheet.deadline"].tap()
        let set = app.buttons["dateSheet.setDeadline"]
        XCTAssertTrue(set.waitForExistence(timeout: 5))
        set.tap()
        XCTAssertTrue(app.screen("dateSheet").waitForNonExistence(timeout: 5))
        let toast = app.screen("tray").staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Due '")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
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
