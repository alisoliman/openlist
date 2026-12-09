//
//  ListsTasksUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// The Lists task view is useful only if it really combines sources and
/// retains their context while using the usual task detail and actions.
final class ListsTasksUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testCombinedTasksShowTheirSourcesAndOpenTheCorrectDetail() {
        let app = launch()
        app.showListsView(tasks: true)
        XCTAssertTrue(app.buttons["lists.filter"].waitForExistence(timeout: 5), "The tasks view is on show")
        let home = app.buttons["Fix the dripping bathroom tap"]
        let work = app.buttons["Close out Q2 retro actions"]
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        XCTAssertTrue(work.exists, "Tasks from distinct lists appear in the same overview")
        XCTAssertTrue((home.value as? String)?.contains("Home") == true)
        XCTAssertTrue((work.value as? String)?.contains("Q3 planning") == true)
        XCTAssertFalse(app.buttons["Try the new ramen place"].exists, "Trashed tasks stay out of the overview")
        XCTAssertFalse(app.buttons["Standup notes"].exists, "Completed tasks stay out of the open overview")
        snapshot(app, "lists-tasks-all")
        home.tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertEqual(app.textFields["detail.title"].value as? String, "Fix the dripping bathroom tap")
        XCTAssertTrue(app.buttons["detail.list"].label.contains("Home"))
        app.buttons["Back to Lists"].tap()
        app.waitForScreen("screen.lists")
        XCTAssertTrue(app.buttons["lists.filter"].waitForExistence(timeout: 5), "The tasks view is on show")
    }

    @MainActor
    func testChooseMultipleListsThenShowAllAgain() {
        let app = launch()
        app.showListsView(tasks: true)
        choose("Reading", in: app)
        XCTAssertEqual(app.buttons["lists.filter"].value as? String, "Reading")
        XCTAssertTrue(app.buttons["Start Piranesi"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Close out Q2 retro actions"].exists)
        choose("Home", in: app)
        XCTAssertEqual(app.buttons["lists.filter"].value as? String, "2 lists")
        XCTAssertTrue(app.buttons["Fix the dripping bathroom tap"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Start Piranesi"].exists)
        XCTAssertFalse(app.buttons["Close out Q2 retro actions"].exists)
        snapshot(app, "lists-tasks-two-sources")
        app.buttons["lists.filter"].tap()
        app.buttons["lists.filter.all"].tap()
        XCTAssertEqual(app.buttons["lists.filter"].value as? String, "All lists")
        XCTAssertTrue(app.buttons["Close out Q2 retro actions"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTaskViewChoicePersistsAndCardsStillOpenLists() {
        let app = launch()
        app.showListsView(tasks: true)
        app.launch()
        app.waitForScreen("screen.lists", timeout: 30)
        XCTAssertTrue(app.buttons["lists.filter"].waitForExistence(timeout: 5), "The tasks view is on show")
        XCTAssertTrue(app.buttons["Fix the dripping bathroom tap"].exists)
        app.showListsView(tasks: false)
        XCTAssertTrue(app.buttons["lists.inbox"].waitForExistence(timeout: 5), "The cards are on show")
        XCTAssertTrue(app.buttons["Weekend in Kyoto"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Weekend in Kyoto"].firstMatch.tap()
        app.waitForScreen("screen.list")
        XCTAssertTrue(app.buttons["Renew passports"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testArchivingASelectedListClearsItsStaleFilter() {
        let app = launch()
        app.showListsView(tasks: true)
        choose("Reading", in: app)
        XCTAssertEqual(app.buttons["lists.filter"].value as? String, "Reading")
        app.showListsView(tasks: false)
        let reading = app.buttons["Reading"].firstMatch
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        reading.press(forDuration: 1)
        app.buttons["Archive"].tap()
        app.showListsView(tasks: true)
        XCTAssertEqual(app.buttons["lists.filter"].value as? String, "All lists")
        XCTAssertFalse(app.buttons["Start Piranesi"].exists)
        XCTAssertTrue(app.buttons["Close out Q2 retro actions"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTaskOverviewScrollsWithoutRevealingSwipeActions() {
        let app = launch()
        app.showListsView(tasks: true)
        let row = app.buttons["Fix the dripping bathroom tap"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let y = row.frame.minY
        let initialMetadata = row.value as? String
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 12, dy: -180)))
        XCTAssertFalse(app.buttons["task.swipe.first"].exists)
        XCTAssertFalse(app.buttons["task.swipe.delete"].exists)
        snapshot(app, "lists-tasks-after-vertical-scroll")
        // "tray" is also the Inbox dock symbol's identifier. Undo uniquely
        // identifies an actual task mutation, and the row must retain its state.
        XCTAssertFalse(app.buttons["tray.action"].exists, "A vertical scroll must not create an undoable task mutation")
        XCTAssertEqual(row.value as? String, initialMetadata)
        XCTAssertTrue(app.buttons["Complete Fix the dripping bathroom tap"].exists)
        XCTAssertLessThan(row.frame.minY, y, "A vertical drag on a task keeps scrolling the page")
    }

    @MainActor
    func testLargeTypeKeepsViewChoiceFiltersAndTaskDetailReachable() {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "lists"])
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        app.waitForScreen("screen.lists", timeout: 45)
        XCTAssertTrue(app.buttons["lists.more"].isHittable)
        XCTAssertGreaterThanOrEqual(app.buttons["lists.more"].frame.height, 44)
        app.showListsView(tasks: true)
        choose("Home", in: app)
        let task = app.buttons["Fix the dripping bathroom tap"]
        for _ in 0..<5 where !task.isHittable { app.swipeUp() }
        XCTAssertTrue(task.isHittable)
        snapshot(app, "lists-tasks-large-type")
        task.tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertEqual(app.textFields["detail.title"].value as? String, "Fix the dripping bathroom tap")
    }

    @MainActor
    func testCalendarTabOpensAndReturnsToOtherTabs() {
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        XCTAssertTrue(app.dock("calendar").isHittable)
        app.dock("calendar").tap()
        app.waitForScreen("screen.calendar")
        XCTAssertTrue(app.dock("calendar").isSelected)
        XCTAssertFalse(app.dock("today").isSelected)
        snapshot(app, "calendar-tab")
        app.dock("lists").tap()
        app.waitForScreen("screen.lists")
        app.dock("today").tap()
        app.waitForScreen("screen.today")
    }

    /// Lists' Someday and Done chips open Find on those tasks alone.
    @MainActor
    func testTheSomedayAndDoneChipsFindTheirTasks() {
        let app = launch()
        let someday = app.buttons["lists.someday"]
        for _ in 0..<4 where !(someday.exists && someday.isHittable) { app.swipeUp() }
        someday.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(app.buttons["Write the interviewers' onboarding guide"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Fix the dripping bathroom tap"].exists, "Only what's set aside for someday")
        app.buttons["Back to Lists"].tap()
        app.waitForScreen("screen.lists")

        let done = app.buttons["lists.done"]
        for _ in 0..<4 where !(done.exists && done.isHittable) { app.swipeUp() }
        done.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(app.buttons["Standup notes"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Fix the dripping bathroom tap"].exists, "Only the done tasks")
        snapshot(app, "lists-done")
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "lists"])
        app.launch()
        let appeared = app.screen("screen.lists").waitForExistence(timeout: 45)
        if !appeared { snapshot(app, "lists-launch-failure") }
        XCTAssertTrue(appeared, "Lists did not appear at launch. \(app.debugDescription)")
        return app
    }

    @MainActor
    private func choose(_ name: String, in app: XCUIApplication) {
        let filter = app.buttons["lists.filter"]
        for _ in 0..<5 where !filter.isHittable { app.swipeUp() }
        filter.tap()
        let choice = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lists.filter.' AND label == %@", name)).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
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
