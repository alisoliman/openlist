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

    /// The example works in both directions. Skipping and relaunching the
    /// same, still empty library must not repeat the welcome.
    func testWelcomeHandsOverToToday() {
        let app = firstLaunch()
        let practice = app.buttons["welcome.practice"]
        XCTAssertTrue(app.staticTexts["Welcome to Openlist"].exists)
        XCTAssertEqual(practice.value as? String, "Open")
        snap(app, "welcome")
        practice.tap()
        XCTAssertEqual(practice.value as? String, "Completed")
        snap(app, "welcome-checked")
        practice.tap()
        XCTAssertEqual(practice.value as? String, "Open")
        app.buttons["welcome.start"].tap()
        app.waitForScreenToClose("screen.welcome")
        app.waitForScreen("screen.today")
        XCTAssertTrue(app.buttons["today.add"].isHittable)
        XCTAssertFalse(app.screen("states.calendar").exists)
        snap(app, "empty-today")
        app.terminate()
        app.launch()
        app.waitForScreen("screen.today", timeout: 30)
        XCTAssertFalse(app.screen("screen.welcome").exists)
        XCTAssertTrue(app.buttons["today.add"].waitForExistence(timeout: 5))
        app.buttons["today.add"].tap()
        app.waitForScreen("screen.capture")
        XCTAssertEqual(app.buttons["capture.dueDate"].value as? String, "Today")
    }

    func testAddFirstTaskFromWelcome() {
        let app = firstLaunch()
        app.buttons["welcome.add"].tap()
        app.waitForScreen("screen.capture")
        XCTAssertEqual(app.buttons["capture.dueDate"].value as? String, "Today")
        let field = app.textViews["capture.field"]
        app.type("Buy oat milk", into: field)
        app.buttons["capture.add"].tap()
        app.waitForScreenToClose("screen.capture")
        app.waitForScreen("screen.today")
        XCTAssertTrue(app.buttons["Complete Buy oat milk"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["today.add"].exists)
        XCTAssertFalse(app.buttons["Complete Take a deep breath"].exists)
    }

    func testWelcomeScrollsAtAccessibilitySizesAndCancellingLeavesTodayEmpty() {
        let app = firstLaunch(large: true)
        let add = app.buttons["welcome.add"]
        for _ in 0..<6 where !add.isHittable { app.swipeUp() }
        XCTAssertTrue(add.isHittable)
        add.tap()
        app.waitForScreen("screen.capture")
        app.buttons["capture.cancel"].tap()
        app.waitForScreenToClose("screen.capture")
        app.waitForScreen("screen.today")
        XCTAssertFalse(app.screen("screen.welcome").exists)
        let action = app.buttons["today.add"]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        // XCTest can consider an offscreen scroll child hittable.
        let dock = app.dock("capture").frame.minY
        for _ in 0..<4 {
            if action.isHittable && action.frame.maxY <= dock { break }
            app.swipeUp()
        }
        XCTAssertLessThanOrEqual(action.frame.maxY, dock)
        XCTAssertTrue(action.isHittable)
        snap(app, "empty-today-large")
        action.tap()
        app.waitForScreen("screen.capture")
    }

    func testEmptyPagesOfferTheRightAction() {
        let app = firstLaunch()
        app.buttons["welcome.start"].tap()
        app.waitForScreenToClose("screen.welcome")
        let home = app.waitForScreen("screen.today")
        let bounds = app.frame
        let today = home.staticTexts["Today"].firstMatch.frame
        let center = home.staticTexts["today.clear"].frame.midY
        let dock = app.dock("capture").frame.minY
        // Compare the page titles themselves, away from the tab labels
        // and keyboard shortcuts. Measure the message independently.
        func checkLayout(_ page: String, message: String, action: String, shot: String? = nil) {
            let name = page.lowercased()
            snap(app, shot ?? "empty-\(name)")
            let screen = app.screen("screen.\(name)")
            let title = screen.staticTexts[page].firstMatch.frame
            XCTAssertLessThan(title.minY, bounds.height * 0.2, "\(page) title \(title)")
            XCTAssertEqual(title.minY, today.minY, accuracy: 1, page)
            XCTAssertEqual(title.minX, today.minX, accuracy: 1, page)
            let heading = screen.staticTexts[message].firstMatch.frame
            XCTAssertEqual(heading.midY, bounds.midY, accuracy: 36, page)
            XCTAssertEqual(heading.midY, center, accuracy: 20, page)
            let button = app.buttons[action]
            XCTAssertTrue(button.isHittable, page)
            XCTAssertEqual(button.frame.midX, bounds.midX, accuracy: 1, page)
            XCTAssertLessThan(button.frame.maxY, dock, page)
        }
        checkLayout("Today", message: "today.clear", action: "today.add")
        app.dock("calendar").tap()
        app.waitForScreen("screen.calendar")
        checkLayout("Calendar", message: "See your events next to your tasks", action: "states.allowCalendar")
        XCTAssertTrue(app.buttons["calendar.new"].isHittable)
        XCTAssertTrue(app.buttons["calendar.month"].isHittable)
        XCTAssertTrue(app.buttons["calendar.day.0"].isHittable)
        app.dock("upcoming").tap()
        app.waitForScreen("screen.upcoming")
        checkLayout("Upcoming", message: "No open tasks this week", action: "upcoming.empty.add")
        app.openInbox()
        checkLayout("Inbox", message: "Inbox is clear", action: "inbox.capture")
        app.buttons["inbox.capture"].tap()
        app.waitForScreen("screen.capture")
        XCTAssertEqual(app.buttons["capture.dueDate"].value as? String, "None")
        app.swipeCaptureDown()
        app.waitForScreenToClose("screen.capture")
        app.dock("lists").tap()
        app.waitForScreen("screen.lists")
        checkLayout("Lists", message: "Make your first list", action: "lists.create")
        XCTAssertFalse(app.buttons["lists.tasks"].exists)
        app.buttons["lists.create"].tap()
        app.waitForScreen("sheet.newList")
        app.type("Garden", into: app.textFields["newList.name"])
        app.buttons["newList.create"].tap()
        app.waitForScreen("screen.list")
        app.buttons["Back to Lists"].tap()
        app.waitForScreen("screen.lists")
        app.buttons["lists.tasks"].tap()
        XCTAssertTrue(app.staticTexts["lists.tasks.empty"].waitForExistence(timeout: 5))
        checkLayout("Lists", message: "lists.tasks.empty", action: "lists.showCards", shot: "lists-tasks-empty")
        app.buttons["lists.showCards"].tap()
        XCTAssertTrue(app.buttons["lists.cards"].isSelected)
        XCTAssertTrue(app.buttons["Garden"].firstMatch.isHittable)
    }

    private func firstLaunch(large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistReviewEmpty": "1"])
        if large {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
                                    "-settings.reducesMotion", "YES"]
        }
        app.launch()
        app.waitForScreen("screen.welcome", timeout: 45)
        return app
    }

    /// New list waits for a name; the colour picked is the list's, and the
    /// list opens empty, its Add a task button adding to it.
    func testNewListSheetMakesAListInItsColourThatOpensEmpty() {
        let app = launch(route: "lists")
        app.waitForScreen("screen.lists", timeout: 30)
        app.buttons["lists.new"].tap()
        XCTAssertTrue(app.screen("sheet.newList").waitForExistence(timeout: 5))
        let create = app.buttons["newList.create"]
        XCTAssertFalse(create.isEnabled, "✓ waits for a name")
        XCTAssertTrue(app.staticTexts["Sections, icon and sharing live in list options later."].exists)
        let name = app.textFields["newList.name"]
        XCTAssertTrue(app.waitForKeyboardToShow(), "The name has the keyboard as the sheet opens")
        app.type("   ", into: name)
        XCTAssertFalse(create.isEnabled, "Spaces aren't a name")
        app.type("Garden", into: name)
        let green = app.buttons["newList.colour.green"]
        green.tap()
        XCTAssertTrue(green.isSelected)
        // ✓ fills once there's a name.
        XCTAssertTrue(create.wait(for: \.isEnabled, toEqual: true, timeout: 5))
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
        XCTAssertTrue(filters.isHittable)
        XCTAssertEqual(filters.value as? String, "16:30", "A timed task gives its time instead of the list")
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
        reviewShot(app, name, settle: 800_000)
    }
}
