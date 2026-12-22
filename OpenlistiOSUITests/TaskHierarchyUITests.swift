import XCTest

final class TaskHierarchyUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// A flag alone doesn't put a task on Today: the flagged parent
    /// stays in its list, and its subtask due tonight shows once, in
    /// Tonight, saying whose it is.
    @MainActor
    func testTodayShowsATonightSubtaskOnceAndSaysWhoseItIs() {
        let app = XCUIApplication.reviewSession()
        app.launch()
        let today = app.waitForScreen("screen.today", timeout: 45)
        XCTAssertEqual(app.dock("today").value as? String, "18% done")

        let depositRows = today.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Pay the ryokan deposit"))
        let deposit = depositRows.firstMatch
        reveal(deposit, in: app)
        XCTAssertEqual(depositRows.count, 1, "A subtask on Today shows once")
        XCTAssertTrue((deposit.value as? String)?.contains("Subtask of Book the ryokan") == true)
        XCTAssertFalse(today.buttons["Book the ryokan"].exists, "A flag alone doesn't put a task on Today")
        let tonight = today.descendants(matching: .any)["today.tonight"]
        XCTAssertTrue(tonight.exists)
        XCTAssertLessThan(tonight.frame.minY, deposit.frame.minY, "It's this evening's")
        snapshot(app, "today-subtasks")

        deposit.tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertEqual(app.textFields["detail.title"].value as? String, "Pay the ryokan deposit")
    }

    @MainActor
    func testInboxExpandsSubtasksWithoutAddingToTriageCount() {
        let parentTitle = "Send Jun the photos from Nara"
        let childTitle = "Pick the best photos"
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistInboxHierarchyFixture": "1",
            "OpenlistOpenRoute": "inbox",
        ])
        app.launch()
        let inbox = app.waitForScreen("screen.inbox", timeout: 45)
        let parent = inbox.buttons[parentTitle]
        let disclosure = inbox.buttons["Subtasks of \(parentTitle)"]
        let child = inbox.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", childTitle)).firstMatch
        let completed = inbox.buttons["Reopen Find the Nara album"]
        reveal(disclosure, in: app)
        XCTAssertEqual(disclosure.value as? String, "Collapsed, 1 of 2 done")
        XCTAssertFalse(child.exists, "Inbox starts with each capture collapsed")
        XCTAssertFalse(completed.exists)
        disclosure.tap()
        reveal(child, in: app)
        XCTAssertEqual(disclosure.value as? String, "Expanded, 1 of 2 done")
        XCTAssertTrue(completed.exists)
        XCTAssertGreaterThan(child.frame.minX, parent.frame.minX)
        XCTAssertGreaterThan(child.frame.minY, parent.frame.minY)
        XCTAssertEqual(inbox.buttons["inbox.triage"].label, "File 6 tasks")
        snapshot(app, "inbox-expanded-subtasks")
        app.dock("upcoming").tap()
        app.waitForScreen("screen.upcoming")
        app.buttons["upcoming.period.someday"].tap()
        XCTAssertTrue(app.buttons["upcoming.period.someday"].isSelected)
        app.openInbox()
        XCTAssertTrue(child.waitForExistence(timeout: 5), "Changing tabs should keep expanded branches open")
        disclosure.tap()
        XCTAssertTrue(child.waitForNonExistence(timeout: 5))
        disclosure.tap()
        reveal(child, in: app)
        child.tap()

        app.waitForScreen("screen.taskDetail")
        XCTAssertEqual(app.textFields["detail.title"].value as? String, childTitle)
        XCTAssertTrue(app.buttons["detail.parent"].label.contains(parentTitle))
    }

    @MainActor
    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let dock = app.dock("capture").frame.minY
        for _ in 0..<6 {
            if element.exists, element.isHittable, element.frame.maxY <= dock { return }
            app.swipeUp()
        }
        XCTFail("The task row must be reachable above the dock: \(element)")
    }
}
