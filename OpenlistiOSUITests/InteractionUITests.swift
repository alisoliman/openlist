//
//  InteractionUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// What the screens say and offer at their edges: a name before Create, an
/// empty list that says so, Find's way out of no results, Trash's × asking
/// on a tap, the timeline's block menu, and a swipe that can't apply saying
/// why.
final class InteractionUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Create waits for a name. The new list's dimmed Select says why on a
    /// tap, and its card says it's empty rather than all done.
    @MainActor
    func testNewListNeedsANameAndSaysItIsEmpty() {
        let app = launch("lists")
        app.buttons["lists.new"].tap()
        let create = app.alerts.buttons["Create"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertFalse(create.isEnabled, "Create waits for a name")
        let name = app.alerts.textFields.firstMatch
        name.tap()
        app.type("   ", into: name)
        XCTAssertFalse(create.isEnabled, "Spaces aren't a name")
        app.type("Garden", into: name)
        XCTAssertTrue(create.isEnabled)
        create.tap()
        app.waitForScreen("screen.list")
        XCTAssertTrue(app.staticTexts["Empty"].waitForExistence(timeout: 5), "Not all done: there's nothing yet")
        app.buttons["list.options"].tap()
        let select = app.buttons["Select tasks"]
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        XCTAssertFalse(select.isEnabled, "Nothing open to select")
        snapshot(app, "list-new-select-disabled")
        app.dismissMenu()
        app.buttons["Back to Lists"].tap()
        app.waitForScreen("screen.lists")
        let card = app.buttons["Garden"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertEqual(card.value as? String, "Empty")
        XCTAssertEqual(app.buttons["Reading"].firstMatch.value as? String, "2 open")
    }

    /// No results offers the done tasks that would match, and a way back to
    /// an empty search.
    @MainActor
    func testFindWithNoResultsOffersDoneTasksAndClearing() {
        let app = launch("find:#travel kasuga", screen: "find")
        let include = app.buttons["Include done tasks"]
        XCTAssertTrue(include.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Clear search"].exists)
        snapshot(app, "find-no-results-done")
        include.tap()
        XCTAssertTrue(app.buttons["Reply to Kasuga about the tatami room"].waitForExistence(timeout: 5))
        // One list holds it: the header names the list (round 5, fix 19).
        XCTAssertTrue(app.staticTexts["1 task in Weekend in Kyoto"].exists)

        let field = app.textFields.firstMatch
        field.tap()
        field.typeText("zebra")
        let clear = app.buttons["Clear search"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        // The search runs off the main thread: wait for its answer.
        XCTAssertTrue(include.waitForNonExistence(timeout: 5), "No done task matches either")
        snapshot(app, "find-no-results")
        clear.tap()
        XCTAssertTrue(app.screen("find.start").waitForExistence(timeout: 5), "An empty search offers labels and lists")
        XCTAssertFalse(app.buttons["#travel, filter"].exists, "Clearing takes the chips out")
    }

    /// The field's clear button empties its chips and words.
    @MainActor
    func testSearchFieldClearButton() {
        let app = launch("find:#travel", screen: "find")
        XCTAssertTrue(app.staticTexts["4 tasks in Weekend in Kyoto"].waitForExistence(timeout: 5))
        app.buttons["Clear"].tap()
        XCTAssertTrue(app.screen("find.start").waitForExistence(timeout: 5), "An empty search offers labels and lists")
        XCTAssertFalse(app.buttons["Clear"].exists)
    }

    /// Erasing for good always asks first: a row's Erase for good, and ⋯'s
    /// Empty Trash.
    @MainActor
    func testTrashAsksBeforeErasing() {
        let app = launch("trash")
        let summary = app.staticTexts["trash.summary"]
        XCTAssertEqual(summary.label, "3 items · kept until you empty it")
        app.staticTexts["Old packing list draft"].press(forDuration: 1.0)
        app.buttons["Erase for good"].tap()
        let erase = app.buttons["Erase"]
        XCTAssertTrue(erase.waitForExistence(timeout: 5), "It asks")
        XCTAssertEqual(summary.label, "3 items · kept until you empty it", "Nothing is erased yet")
        snapshot(app, "trash-tap-asks")
        erase.tap()
        let two = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH '2 items'"), object: summary)
        XCTAssertEqual(XCTWaiter().wait(for: [two], timeout: 5), .completed)
        app.buttons["trash.more"].tap()
        app.buttons["Empty Trash"].tap()
        XCTAssertTrue(app.buttons["Empty Trash"].firstMatch.waitForExistence(timeout: 5), "Empty Trash asks too")
        app.buttons.matching(NSPredicate(format: "label == 'Empty Trash'")).allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.descendants(matching: .any)["trash.empty"].waitForExistence(timeout: 5))
    }

    /// A planned block's menu moves it by a quarter hour or takes it off the
    /// calendar, as VoiceOver's actions do.
    @MainActor
    func testTimelineBlockMenu() {
        let app = launch("timeline")
        let block = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Update the design role scorecard, 13:00 to 13:30'")).firstMatch
        XCTAssertTrue(block.waitForExistence(timeout: 5))
        block.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Move 15 minutes earlier"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Move 15 minutes later"].exists)
        snapshot(app, "timeline-block-menu")
        app.buttons["Take off the calendar"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts["Took “Update the design role scorecard” off the calendar"]
            .waitForExistence(timeout: 5))
    }

    /// A swipe right on an archived list's task still opens its date.
    @MainActor
    func testSwipeRightOnAnArchivedListsTaskOpensItsDate() {
        let app = launch("lists")
        app.buttons["Reading"].firstMatch.press(forDuration: 1)
        app.buttons["Archive"].tap()
        XCTAssertTrue(app.staticTexts["Archived “Reading”"].waitForExistence(timeout: 5))
        app.launchEnvironment["OpenlistOpenRoute"] = "list:Reading"
        app.launch()
        app.waitForScreen("screen.list", timeout: 30)
        let row = app.screen("task.swipe.Start Piranesi")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)))
        XCTAssertTrue(app.screen("dateSheet").waitForExistence(timeout: 5))
        snapshot(app, "swipe-archived-date-sheet")
    }

    /// Pulling down isn't the only way into Search, nor a swipe into
    /// selecting: the ⋯ menus offer both. A result ticks with Undo.
    @MainActor
    func testMenusOfferSearchAndSelect() {
        let app = launch("today")
        app.pickFromMenu("today.options", "Search")
        app.waitForScreen("screen.search")
        let field = app.textFields["search.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("piranesi")
        let checkbox = app.screen("screen.search").buttons["Complete Start Piranesi"]
        XCTAssertTrue(checkbox.waitForExistence(timeout: 5))
        checkbox.tap()
        // Done at once, not after a dwell the result has no countdown for.
        let ticked = app.screen("screen.search").buttons["Reopen Start Piranesi"]
        XCTAssertTrue(ticked.waitForExistence(timeout: 2), "A ticked result shows done straight away")
        XCTAssertFalse(checkbox.exists)
        let undo = app.screen("screen.search").buttons["tray.action"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Ticking a result offers Undo, on Search")
        XCTAssertTrue(undo.isHittable)
        undo.tap()
        XCTAssertTrue(checkbox.waitForExistence(timeout: 5), "Undo opens it again")
        XCTAssertFalse(ticked.exists)
        app.buttons["search.cancel"].tap()
        XCTAssertTrue(app.screen("screen.search").waitForNonExistence(timeout: 5))

        app.pickFromMenu("today.options", "Select tasks")
        XCTAssertTrue(app.staticTexts["0 selected"].waitForExistence(timeout: 5), "Today selects from its menu")
        app.buttons["select.done"].firstMatch.tap()

        app.dock("lists").tap()
        app.waitForScreen("screen.lists")
        app.pickFromMenu("lists.more", "Search")
        app.waitForScreen("screen.search")
        app.buttons["search.cancel"].tap()

        app.launchEnvironment["OpenlistOpenRoute"] = "calendar"
        app.launch()
        app.waitForScreen("screen.calendar", timeout: 30)
        app.pickFromMenu("calendar.options", "Select tasks")
        XCTAssertTrue(app.staticTexts["0 selected"].waitForExistence(timeout: 5), "Calendar selects from its menu")
        app.buttons["select.done"].firstMatch.tap()
        app.pickFromMenu("calendar.options", "Search")
        app.waitForScreen("screen.search")
    }

    @MainActor
    private func launch(_ route: String, screen: String? = nil) -> XCUIApplication {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": route])
        app.launch()
        app.waitForScreen("screen.\(screen ?? route)", timeout: 45)
        return app
    }

    @MainActor
    private func snapshot(_ app: XCUIApplication, _ name: String) {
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
