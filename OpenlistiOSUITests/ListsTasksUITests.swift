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

    /// Someday is a filter in Upcoming. Done remains available under Lists.
    @MainActor
    func testSomedayAndDoneFindTheirTasks() {
        let app = launch()
        app.dock("upcoming").tap()
        app.waitForScreen("screen.upcoming")
        app.buttons["upcoming.period.someday"].tap()
        XCTAssertTrue(app.buttons["upcoming.period.someday"].isSelected)
        XCTAssertTrue(app.buttons["Send Jun the photos from Nara"].waitForExistence(timeout: 5), "Undated Inbox task")
        XCTAssertTrue(app.buttons["Finish The Overstory"].exists, "Undated task in a list")
        XCTAssertTrue(app.buttons["Write the interviewers' onboarding guide"].exists, "Explicit Someday choice")
        XCTAssertFalse(app.buttons["Fix the dripping bathroom tap"].exists, "A dated task stays out of Someday")
        XCTAssertFalse(app.buttons["Draft Q3 OKRs"].exists, "So does a task already placed on the calendar")
        app.dock("lists").tap()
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
    func testUpcomingSwitchesHorizonsAndFiltersWithoutChangingTasks() {
        let app = launch()
        app.dock("upcoming").tap()
        app.waitForScreen("screen.upcoming")
        XCTAssertTrue(app.buttons["upcoming.period.week"].isSelected)
        XCTAssertTrue(app.buttons["upcoming.filters"].isHittable)
        let date = app.buttons["upcoming.date"]
        XCTAssertFalse(date.exists)
        XCTAssertFalse(app.buttons["upcoming.lists"].exists)
        XCTAssertFalse(app.buttons["upcoming.applied"].exists)
        let earlier = app.buttons["upcoming.earlier"]
        earlier.tap()
        XCTAssertTrue(app.buttons["Close out Q2 retro actions"].waitForNonExistence(timeout: 5))
        earlier.tap()
        XCTAssertTrue(app.buttons["Close out Q2 retro actions"].waitForExistence(timeout: 5))
        app.openUpcomingFilters()
        let deadlines = app.buttons["upcoming.deadlines"]
        XCTAssertTrue(deadlines.isHittable)
        XCTAssertTrue(date.label.contains("All days"))
        snapshot(app, "upcoming-filters")
        deadlines.tap()
        XCTAssertTrue(deadlines.isSelected)
        let market = app.buttons["Reserve the Nishiki market tour"]
        XCTAssertTrue(market.waitForExistence(timeout: 5), "A deadline in this week")
        XCTAssertFalse(app.buttons["Fix the dripping bathroom tap"].exists)
        app.buttons["upcoming.period.month"].tap()
        XCTAssertTrue(app.buttons["upcoming.period.month"].isSelected)
        XCTAssertTrue(date.label.contains("All weeks"))
        XCTAssertTrue(deadlines.isSelected, "The month keeps the active filter")
        app.buttons["upcoming.clear"].firstMatch.tap()
        XCTAssertFalse(deadlines.isSelected)
        app.buttons["upcoming.next"].tap()
        let today = app.buttons["upcoming.today"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        today.tap()
        XCTAssertFalse(today.exists)
        app.buttons["upcoming.period.week"].tap()
        app.pickFromMenu("upcoming.date", "Today")
        XCTAssertTrue(date.label.contains("Today"))
        XCTAssertFalse(earlier.exists)
        snapshot(app, "upcoming-selected-day")
        app.pickFromMenu("upcoming.date", "All days")
        XCTAssertTrue(date.label.contains("All days"))
        XCTAssertTrue(earlier.waitForExistence(timeout: 5))
        app.dock("lists").tap()
        app.waitForScreen("screen.lists")
    }

    @MainActor
    func testUpcomingKeepsSelectionAlignedWhileScrolling() {
        let app = launch()
        app.dock("upcoming").tap()
        app.waitForScreen("screen.upcoming")
        let title = "Close out Q2 retro actions"
        let row = app.screen("task.swipe.\(title)")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let resting = row.frame
        app.pickFromMenu("upcoming.more", "Select tasks")
        let done = app.buttons["select.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        let rightEdge = done.frame.maxX
        let task = app.buttons[title]
        task.tap()
        XCTAssertTrue(task.isSelected)
        XCTAssertEqual(row.frame.minY, resting.minY, accuracy: 1)
        XCTAssertEqual(row.frame.height, resting.height, accuracy: 1)
        snapshot(app, "upcoming-selection")
        app.swipeUp()
        XCTAssertFalse(app.buttons["upcoming.period.week"].isHittable, "The large header has scrolled away")
        XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(done.frame.maxX, rightEdge, accuracy: 1)
        XCTAssertEqual(app.staticTexts["select.count"].label, "1 selected")
        snapshot(app, "upcoming-pinned-selection")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testUpcomingJumpsToDatesWithoutFiltering() {
        let app = launch()
        app.dock("upcoming").tap()
        app.waitForScreen("screen.upcoming")
        let carried = app.buttons["Close out Q2 retro actions"]
        app.buttons["upcoming.earlier"].tap()
        XCTAssertTrue(carried.waitForNonExistence(timeout: 5))

        app.pageBarButton("upcoming.jump").tap()
        let tomorrow = app.buttons["Tomorrow"]
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 5))
        snapshot(app, "upcoming-date-menu", fullScreen: true)
        tomorrow.tap()
        // Test the actual landing position. The whole row must be between
        // the compact toolbar and the dock, with Friday still below it.
        let booking = app.screen("task.swipe.Book the ryokan")
        let friday = app.screen("task.swipe.Prep board update slides")
        XCTAssertTrue(booking.waitForExistence(timeout: 5))
        XCTAssertTrue(friday.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["upcoming.clear"].exists)
        // The large and compact bars host separate copies of the menu.
        // Resolve the visible one again after the page scrolls.
        let menus = app.buttons.matching(identifier: "upcoming.jump")
        let compactJump = app.pageBarButton("upcoming.jump")
        XCTAssertTrue(compactJump.wait(for: \.isHittable, toEqual: true, timeout: 5),
                      "The compact bar keeps Jump to date. Menu frames \(menus.allElementsBoundByIndex.map(\.frame)), booking \(booking.frame)")
        XCTAssertGreaterThan(booking.frame.minY, compactJump.frame.maxY)
        XCTAssertGreaterThanOrEqual(friday.frame.minY, booking.frame.maxY)
        XCTAssertLessThan(friday.frame.maxY, app.dock("upcoming").frame.minY)
        snapshot(app, "upcoming-date-jump")

        app.pickFromMenu("upcoming.jump", "Carried over")
        XCTAssertTrue(carried.waitForExistence(timeout: 5), "The jump opens a folded section")
        XCTAssertGreaterThanOrEqual(carried.frame.minY, app.pageBarButton("upcoming.jump").frame.maxY)
        XCTAssertLessThan(carried.frame.maxY, app.dock("upcoming").frame.minY)
        app.pickFromMenu("upcoming.jump", "Back to top")
        XCTAssertFalse(app.buttons["upcoming.date"].exists, "Jumping does not open filters")
        app.openUpcomingFilters()
        app.pickFromMenu("upcoming.date", "Today")
        XCTAssertTrue(app.buttons["upcoming.date"].label.contains("Today"))
        XCTAssertTrue(menus.firstMatch.waitForNonExistence(timeout: 5),
                      "One section has no other headings to visit")
        app.buttons["upcoming.clear"].firstMatch.tap()
        app.pickFromMenu("upcoming.jump", "Tomorrow")
        app.buttons["Book the ryokan"].tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertEqual(app.textFields["detail.title"].value as? String, "Book the ryokan")
    }

    @MainActor
    func testUpcomingListAndLabelStaySelectedAcrossTabsAndDetail() {
        let app = launch()
        app.dock("upcoming").tap()
        app.waitForScreen("screen.upcoming")
        app.openUpcomingFilters()
        app.pickFromMenu("upcoming.lists", "Weekend in Kyoto")
        app.pickFromMenu("upcoming.labels", "travel")
        let market = app.buttons["Reserve the Nishiki market tour"]
        XCTAssertTrue(market.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Close out Q2 retro actions"].exists)
        let toggle = app.buttons["upcoming.filters"]
        let applied = app.buttons["upcoming.applied"]
        toggle.tap()
        XCTAssertTrue(applied.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.buttons["upcoming.lists"].exists)
        XCTAssertTrue(app.buttons["upcoming.clear"].firstMatch.isHittable)
        XCTAssertTrue(market.isHittable)
        snapshot(app, "upcoming-active")
        applied.tap()
        XCTAssertTrue(app.buttons["upcoming.lists"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["upcoming.lists"].label.contains("Weekend in Kyoto"))
        XCTAssertTrue(app.buttons["upcoming.labels"].label.contains("travel"))
        toggle.tap()
        XCTAssertTrue(applied.waitForExistence(timeout: 5))
        app.dock("inbox").tap()
        app.waitForScreen("screen.inbox")
        app.dock("upcoming").tap()
        XCTAssertTrue(market.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["upcoming.clear"].exists)
        market.tap()
        app.waitForScreen("screen.taskDetail")
        app.buttons["Back to Upcoming"].tap()
        app.waitForScreen("screen.upcoming")
        XCTAssertTrue(applied.waitForExistence(timeout: 5))
        app.buttons["upcoming.clear"].firstMatch.tap()
        XCTAssertTrue(applied.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["upcoming.lists"].exists)
        XCTAssertTrue(app.buttons["Close out Q2 retro actions"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testUpcomingCaptureOffersTheFilteredLabelForEachNewTask() {
        let app = launch()
        app.dock("upcoming").tap()
        app.waitForScreen("screen.upcoming")
        app.openUpcomingFilters()
        app.pickFromMenu("upcoming.lists", "Weekend in Kyoto")
        app.pickFromMenu("upcoming.labels", "travel")
        app.dock("capture").tap()
        app.waitForScreen("screen.capture")
        let field = app.textViews["capture.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.type("Pack the paper map", into: field)
        let hint = app.buttons["capture.understood"]
        XCTAssertTrue(hint.label.contains("#travel"))
        snapshot(app, "upcoming-suggested-label")
        app.pickFromMenu("capture.understood", "Remove #travel")
        XCTAssertTrue(hint.waitForNonExistence(timeout: 5))
        app.type("\n", into: field)
        let added = app.screen("capture.added")
        XCTAssertTrue(added.waitForExistence(timeout: 5))
        XCTAssertEqual(added.label, "Added “Pack the paper map” to Weekend in Kyoto")
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        app.type("Check the train tickets", into: field)
        app.buttons["capture.add"].tap()
        app.waitForScreen("screen.upcoming")
        XCTAssertTrue(app.buttons["Check the train tickets"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Pack the paper map"].exists)
        // Remove just the label. Both tasks belong to this list.
        app.openUpcomingFilters()
        app.pickFromMenu("upcoming.labels", "All labels")
        XCTAssertTrue(app.buttons["Pack the paper map"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Check the train tickets"].exists)
        snapshot(app, "upcoming-captured-tasks")
    }

    @MainActor
    func testOpenCurrentPeriodsAndCaptureInSomeday() {
        let app = launch()
        app.dock("calendar").tap()
        app.waitForScreen("screen.calendar")
        app.buttons["calendar.month"].tap()
        app.waitForScreen("screen.upcoming")
        XCTAssertTrue(app.buttons["upcoming.period.month"].isSelected)
        app.openUpcomingFilters()
        let flagged = app.buttons["upcoming.flagged"]
        flagged.tap()
        XCTAssertTrue(app.buttons["upcoming.clear"].waitForExistence(timeout: 5))
        XCTAssertTrue(flagged.isSelected)
        app.dock("today").tap()
        app.waitForScreen("screen.today")
        app.buttons["today.date"].tap()
        app.waitForScreen("screen.upcoming")
        XCTAssertTrue(app.buttons["upcoming.period.week"].isSelected)
        app.openUpcomingFilters()
        XCTAssertFalse(app.buttons["upcoming.flagged"].isSelected, "An explicit jump starts with the whole week")
        app.buttons["upcoming.period.someday"].tap()
        XCTAssertTrue(app.buttons["upcoming.period.someday"].isSelected)
        XCTAssertTrue(flagged.isHittable, "Someday keeps the filters open")
        XCTAssertFalse(app.buttons["upcoming.date"].exists, "Someday does not filter by date")
        app.dock("capture").tap()
        app.waitForScreen("screen.capture")
        let field = app.textViews["capture.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.type("Learn to bind a book", into: field)
        XCTAssertEqual(app.buttons["capture.dueDate"].value as? String, "Someday")
        app.buttons["capture.add"].tap()
        app.waitForScreen("screen.upcoming")
        XCTAssertTrue(app.buttons["Learn to bind a book"].waitForExistence(timeout: 5))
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
    private func snapshot(_ app: XCUIApplication, _ name: String, fullScreen: Bool = false) {
        let shot = fullScreen ? XCUIScreen.main.screenshot() : app.screenshot()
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
