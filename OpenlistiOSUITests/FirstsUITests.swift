//
//  FirstsUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// The screens the design canvas added for firsts and ends: First launch
/// (`PhoneWelcome`), New list (`PhoneNewList`) and the empty list it opens
/// on (`PhoneEmptyList`), Today with everything done (`PhoneAllDone`), and
/// Today at the accessibility sizes (`PhoneLargeText`). With
/// `OPENLIST_SHOTS_DIR` in the runner's environment each state is saved
/// there too.
@MainActor
final class FirstsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// First launch says what the app is, and Start hands over to Today.
    func testWelcomeHandsOverToToday() {
        let app = launch(route: "welcome")
        let welcome = app.screen("screen.welcome")
        XCTAssertTrue(welcome.waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Start with today."].exists)
        XCTAssertTrue(app.staticTexts["Open Upcoming to see this week, this month or Someday."].exists)
        XCTAssertTrue(app.staticTexts["Inbox catches the rest."].exists)
        XCTAssertFalse(app.buttons["Bring tasks from Reminders or Things"].exists, "First launch offers no import")
        snap(app, "welcome")
        app.buttons["welcome.start"].tap()
        XCTAssertTrue(welcome.waitForNonExistence(timeout: 5))
        app.waitForScreen("screen.today")
        XCTAssertTrue(app.dock("capture").isHittable)
    }

    /// New list waits for a name; the colour picked is the list's, and the
    /// list opens empty, its New task row adding to it.
    func testNewListSheetMakesAListInItsColourThatOpensEmpty() {
        let app = launch(route: "lists")
        app.waitForScreen("screen.lists", timeout: 30)
        app.buttons["lists.new"].tap()
        XCTAssertTrue(app.screen("sheet.newList").waitForExistence(timeout: 5))
        let create = app.buttons["newList.create"]
        XCTAssertFalse(create.isEnabled, "✓ waits for a name")
        XCTAssertEqual(app.staticTexts["Sections, icon and sharing live in list options later."].exists, true)
        let name = app.textFields["newList.name"]
        XCTAssertTrue(app.waitForKeyboardToShow(), "The name has the keyboard as the sheet opens")
        app.type("   ", into: name)
        XCTAssertFalse(create.isEnabled, "Spaces aren't a name")
        app.type("Garden", into: name)
        let green = app.buttons["newList.colour.green"]
        green.tap()
        XCTAssertTrue(green.isSelected)
        // ✓ fills once there's a name.
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: create)], timeout: 5)
        snap(app, "new-list")
        create.tap()
        app.waitForScreen("screen.list")
        XCTAssertEqual(app.buttons["list.icon"].value as? String, "Green")
        let row = app.buttons["list.newTask"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["list.empty"].exists)
        XCTAssertFalse(app.buttons["list.share"].exists, "Nothing to share yet")
        snap(app, "empty-list")
        row.tap()
        XCTAssertTrue(app.screen("screen.capture").waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["capture.list"].value as? String, "Garden")
    }

    /// Everything done: the full ring, what tomorrow holds and the way to
    /// it, and Done today folded at the end.
    func testAllDoneSaysWhatTomorrowHolds() {
        let app = launch(route: "all-done")
        app.waitForScreen("screen.today", timeout: 30)
        XCTAssertTrue(app.staticTexts["All done"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["today.tomorrow"].label, "Tomorrow has 1 task.", "Book the ryokan, tomorrow")
        XCTAssertTrue(app.buttons["today.done"].label.hasPrefix("Done today"))
        snap(app, "all-done")
        app.buttons["today.lookAtTomorrow"].tap()
        app.waitForScreen("screen.timeline")
    }

    /// The last tick on Today, once its undo window has passed, brings All
    /// done in, its ring filling.
    func testTheLastTickBringsAllDone() {
        let app = launch(route: "all-done:last")
        app.waitForScreen("screen.today", timeout: 30)
        let tick = app.buttons["Complete Pay the ryokan deposit"]
        XCTAssertTrue(tick.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["All done"].exists)
        tick.tap()
        XCTAssertTrue(app.staticTexts["All done"].waitForExistence(timeout: 15))
    }

    /// At the largest sizes Today's titles wrap and its rows say their list
    /// under them, or their time.
    func testTodayAtTheLargestSizesSaysListsUnderTitles() {
        let app = launch(route: "today", contentSize: "UICTContentSizeCategoryAccessibilityXXXL")
        app.waitForScreen("screen.today", timeout: 30)
        let tap = app.buttons["Fix the dripping bathroom tap"]
        XCTAssertTrue(tap.waitForExistence(timeout: 10))
        XCTAssertTrue((tap.value as? String ?? "").contains("Home"), "Its list under the title: \(tap.value ?? "")")
        let filters = app.buttons["Order new water filters"]
        for _ in 0..<6 where !(filters.exists && filters.isHittable) { app.swipeUp() }
        XCTAssertFalse((filters.value as? String ?? "").contains("Home"), "A time says enough: \(filters.value ?? "")")
        snap(app, "today-large-text")
    }

    // MARK: Helpers

    private func launch(route: String, contentSize: String? = nil) -> XCUIApplication {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": route])
        if let contentSize { app.launchArguments += ["-UIPreferredContentSizeCategoryName", contentSize] }
        app.launch()
        return app
    }

    private func snap(_ app: XCUIApplication, _ name: String) {
        usleep(800_000)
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
