//
//  ListsTasksUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// Lists' page and where what its ⋯ held went: every task is Search's Open
/// filter, archived lists end the Done chip's page.
final class ListsTasksUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Lists' bar has only + (`PhoneLists`): no ⋯. Every task across the
    /// lists is Search's Open filter with nothing typed, each with its list,
    /// and opens its own page.
    @MainActor
    func testSearchsOpenFilterListsEveryTask() {
        let app = launch()
        XCTAssertTrue(app.buttons["lists.new"].exists)
        XCTAssertFalse(app.buttons["lists.more"].exists, "Lists' bar has only +")
        app.dock("today").tap()
        app.waitForScreen("screen.today")
        app.pickFromMenu("today.options", "Search")
        let search = app.waitForScreen("screen.search")
        search.buttons["search.filter.open"].tap()
        let home = search.buttons["Fix the dripping bathroom tap"]
        let work = search.buttons["Close out Q2 retro actions"]
        XCTAssertTrue(home.waitForExistence(timeout: 5), "Every open task, nothing typed")
        XCTAssertTrue(work.exists, "From every list")
        XCTAssertTrue((home.value as? String)?.contains("Home") == true)
        XCTAssertTrue((work.value as? String)?.contains("Q3 planning") == true)
        XCTAssertFalse(search.buttons["Standup notes"].exists, "Done tasks are Done's")
        snapshot(app, "search-all-open")
        home.tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertEqual(app.textFields["detail.title"].value as? String, "Fix the dripping bathroom tap")
    }

    /// An archived list is at the end of the Done chip's page, under a
    /// quiet Archived lists, and opens from there.
    @MainActor
    func testArchivedListsEndTheDonePage() {
        let app = launch()
        let reading = app.buttons["Reading"].firstMatch
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        reading.press(forDuration: 1)
        app.buttons["Archive"].tap()
        XCTAssertTrue(reading.waitForNonExistence(timeout: 5), "Archived, it leaves the lists")
        let done = app.buttons["lists.done"]
        for _ in 0..<4 where !(done.exists && done.isHittable) { app.swipeUp() }
        done.tap()
        app.waitForScreen("screen.find")
        let header = app.staticTexts["Archived lists"]
        let archived = app.buttons["find.archived.Reading"]
        for _ in 0..<6 where !(archived.exists && archived.isHittable) { app.swipeUp() }
        XCTAssertTrue(header.exists && archived.isHittable, "At the end of Done's page")
        snapshot(app, "lists-done-archived")
        archived.tap()
        app.waitForScreen("screen.list")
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
