//
//  IPadShellUITests.swift
//  OpenlistiOSUITests
//

import UIKit
import XCTest

@MainActor
final class IPadShellUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testSidebarFindFromTodayAndInbox() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        let find = sidebar("find", in: app)
        find.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(find.isSelected)
        sidebar("inbox", in: app).tap()
        app.waitForScreen("screen.inbox")
        find.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(find.isSelected)
    }

    func testSidebarNavigationWithinListsAndSelection() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)

        let lists = sidebar("lists", in: app)
        let find = sidebar("find", in: app)
        XCTAssertGreaterThanOrEqual(lists.frame.height, 44)
        XCTAssertGreaterThanOrEqual(find.frame.height, 44)
        lists.tap()
        app.waitForScreen("screen.lists")
        XCTAssertTrue(lists.isSelected)
        find.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(find.isSelected)
        XCTAssertFalse(lists.isSelected)
        find.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(find.isSelected)
        // The sidebar is the way between its places: Find, lit there, has
        // no back link to Lists, another of them.
        XCTAssertFalse(app.buttons["Back to Lists"].exists)
        lists.tap()
        app.waitForScreen("screen.lists")
        XCTAssertTrue(lists.isSelected)

        let list = listShortcut("Weekend in Kyoto", in: app)
        XCTAssertGreaterThanOrEqual(list.frame.height, 44)
        list.tap()
        app.waitForScreen("screen.list")
        XCTAssertTrue(list.isSelected)
        XCTAssertFalse(lists.isSelected)
        XCTAssertFalse(app.buttons["Back to Lists"].exists)
        find.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(find.isSelected)
        XCTAssertFalse(list.isSelected)
        lists.tap()
        app.waitForScreen("screen.lists")
        XCTAssertTrue(lists.isSelected)

        sidebar("inbox", in: app).tap()
        app.waitForScreen("screen.inbox")
        XCTAssertTrue(sidebar("inbox", in: app).isSelected)
        XCTAssertFalse(lists.isSelected)
    }

    func testFindKeepsListFilterAfterBack() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        sidebar("lists", in: app).tap()
        app.waitForScreen("screen.lists")
        app.showListsView(tasks: true)
        let filter = app.buttons["lists.filter"]
        for _ in 0..<5 where !filter.isHittable { app.swipeUp() }
        filter.tap()
        let reading = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lists.filter.' AND label == %@", "Reading")).firstMatch
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        reading.tap()
        XCTAssertEqual(filter.value as? String, "Reading")

        sidebar("find", in: app).tap()
        app.waitForScreen("screen.find")
        sidebar("lists", in: app).tap()
        app.waitForScreen("screen.lists")
        XCTAssertEqual(filter.value as? String, "Reading", "Coming back to Lists should keep the selected list filter")
    }

    func testSidebarAndDetailAreBothUsableInLandscape() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)

        let inbox = sidebar("inbox", in: app)
        let todayTask = app.buttons["Close out Q2 retro actions"]
        XCTAssertTrue(inbox.isHittable)
        XCTAssertTrue(todayTask.isHittable)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertLessThanOrEqual(inbox.frame.maxX, todayTask.frame.minX, "The sidebar and Today occupy separate columns")
        XCTAssertFalse(app.dock("today").exists)

        inbox.tap()
        app.waitForScreen("screen.inbox")
        XCTAssertTrue(inbox.isSelected)
        XCTAssertFalse(sidebar("today", in: app).isSelected)
        sidebar("calendar", in: app).tap()
        app.waitForScreen("screen.calendar")
        sidebar("lists", in: app).tap()
        app.waitForScreen("screen.lists")
        sidebar("find", in: app).tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(sidebar("find", in: app).isSelected)

        // Settings is a place in the detail column, lit in the sidebar,
        // not a sheet over the place before it.
        let settings = sidebar("settings", in: app)
        settings.tap()
        app.waitForScreen("screen.settings")
        XCTAssertTrue(settings.isSelected)
        XCTAssertFalse(sidebar("find", in: app).isSelected)
        XCTAssertFalse(app.buttons["settings.done"].exists)
        XCTAssertTrue(inbox.isHittable)
        sidebar("find", in: app).tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(sidebar("find", in: app).isSelected)
        XCTAssertFalse(settings.isSelected)
    }

    func testListShortcutOpensTaskDetailAndKeepsCaptureInThatList() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)

        let list = listShortcut("Weekend in Kyoto", in: app)
        XCTAssertTrue(list.isHittable)
        list.tap()
        app.waitForScreen("screen.list")
        XCTAssertTrue(list.isSelected)
        app.buttons["Renew passports"].tap()
        let detail = app.waitForScreen("screen.taskDetail")
        // A landscape window sets the task in a column beside its list,
        // which stays on show, rather than over it.
        let page = app.screen("screen.list")
        XCTAssertTrue(page.isHittable)
        XCTAssertLessThanOrEqual(page.frame.maxX, detail.frame.minX + 1, "The task opens beside its list")
        XCTAssertTrue(list.isHittable)
        XCTAssertTrue(list.isSelected)
        XCTAssertTrue(sidebar("capture", in: app).isHittable)
        XCTAssertEqual(app.textFields["detail.title"].value as? String, "Renew passports")
        // Another row picked in the list takes the column's place.
        app.buttons["Book the ryokan"].tap()
        expectTitle("Book the ryokan", in: app)
        app.buttons["column.close"].tap()
        app.waitForScreenToClose("screen.taskDetail")
        app.waitForScreen("screen.list")

        sidebar("capture", in: app).tap()
        let capture = app.waitForScreen("screen.capture")
        let destination = capture.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Weekend in Kyoto")).firstMatch
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        XCTAssertTrue(destination.isSelected)
        // No Cancel on the 2030 sheet: Esc puts it away.
        app.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
        XCTAssertTrue(list.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(list.isSelected)
    }

    func testRotatingKeepsTheListAndTaskOpenedAtLaunch() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "task:Renew passports"])
        app.launch()
        let detail = app.waitForScreen("screen.taskDetail", timeout: 20)
        XCTAssertLessThan(app.frame.width, app.frame.height)
        // Portrait sets the task in a column beside its list too, as halves
        // of the width, rather than over it.
        let page = app.screen("screen.list")
        XCTAssertTrue(page.wait(for: \.isHittable, toEqual: true, timeout: 10), "The list stays on show beside the task")
        XCTAssertLessThanOrEqual(page.frame.maxX, detail.frame.minX + 1, "The task opens beside its list")
        XCTAssertGreaterThan(detail.frame.width, app.frame.width / 2 - 20)

        XCUIDevice.shared.orientation = .landscapeLeft
        let list = listShortcut("Weekend in Kyoto", in: app)
        XCTAssertTrue(list.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertTrue(list.isSelected)
        XCTAssertEqual(app.textFields["detail.title"].value as? String, "Renew passports")
        XCTAssertTrue(page.wait(for: \.isHittable, toEqual: true, timeout: 10))
        app.buttons["column.close"].tap()
        app.waitForScreenToClose("screen.taskDetail")
        app.waitForScreen("screen.list")
    }

    /// A task's History opens inside the task's column in portrait, the list
    /// still beside it, and its back goes to the task.
    func testPortraitOpensHistoryInsideTheTaskColumn() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "task:Renew passports"])
        app.launch()
        let detail = app.waitForScreen("screen.taskDetail", timeout: 20)
        let page = app.screen("screen.list")
        XCTAssertTrue(page.wait(for: \.isHittable, toEqual: true, timeout: 10))
        let column = detail.frame
        let history = app.buttons["detail.history"]
        // Clear of Trash and Start working, which stand over the column's foot.
        let trash = app.buttons["detail.trash"]
        for _ in 0..<6 where !(history.exists && history.isHittable && history.frame.maxY <= trash.frame.minY) {
            detail.swipeUp()
        }
        history.tap()
        let historyPage = app.waitForScreen("screen.taskHistory")
        XCTAssertTrue(page.isHittable, "The list stays beside the task's History")
        XCTAssertEqual(historyPage.frame.minX, column.minX, accuracy: 1, "History opens inside the task's column")
        XCTAssertEqual(historyPage.frame.width, column.width, accuracy: 1)
        app.buttons["Back to Renew passports"].tap()
        app.waitForScreenToClose("screen.taskHistory")
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(page.isHittable)
    }

    /// Portrait gives the page the whole width: the sidebar starts hidden,
    /// comes in over the page from the bar's sidebar button or a swipe from
    /// the edge, and goes once a place is picked; Today has its hours beside
    /// its tasks, as in landscape. Turned to landscape, the sidebar is beside
    /// the page again.
    func testPortraitKeepsTheSidebarOverThePageUntilAskedFor() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication.reviewSession()
        app.launch()
        let today = app.waitForScreen("screen.today", timeout: 20)
        XCTAssertLessThan(app.frame.width, app.frame.height)
        let inbox = sidebar("inbox", in: app)
        XCTAssertFalse(inbox.isHittable, "The sidebar starts hidden in portrait")
        XCTAssertEqual(today.frame.minX, app.frame.minX, accuracy: 1, "Today starts at the window's edge")
        let hours = app.screen("screen.timeline")
        XCTAssertTrue(hours.waitForExistence(timeout: 5), "Today's hours sit beside its tasks")
        XCTAssertGreaterThanOrEqual(hours.frame.minX, today.frame.maxX - 1)

        let toggle = app.buttons.matching(NSPredicate(format: "identifier == 'ToggleSidebar' OR label IN {'Show Sidebar', 'Sidebar'}"))
            .firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "The bar has a sidebar button")
        toggle.tap()
        XCTAssertTrue(inbox.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(today.frame.minX, app.frame.minX, accuracy: 1, "The sidebar comes in over the page, not beside it")
        inbox.tap()
        app.waitForScreen("screen.inbox")
        XCTAssertTrue(inbox.wait(for: \.isHittable, toEqual: false, timeout: 5), "Picking a place puts the sidebar away")

        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(inbox.wait(for: \.isHittable, toEqual: true, timeout: 5), "A swipe from the edge brings the sidebar")
        XCTAssertTrue(inbox.isSelected)
        sidebar("lists", in: app).tap()
        app.waitForScreen("screen.lists")
        XCTAssertTrue(inbox.wait(for: \.isHittable, toEqual: false, timeout: 5))

        XCUIDevice.shared.orientation = .landscapeLeft
        let lists = sidebar("lists", in: app)
        XCTAssertTrue(lists.wait(for: \.isHittable, toEqual: true, timeout: 10), "Landscape sets the sidebar beside the page")
        XCTAssertTrue(lists.isSelected)
        XCTAssertLessThanOrEqual(lists.frame.maxX, app.screen("screen.lists").frame.minX + 1)
    }

    /// On an iPad the Inbox triages beside its rows: the first capture's
    /// card is on show, a tap on a row shows its card, and a decision moves
    /// on to the next row still to triage, coming round to the first at the
    /// end. Triage one by one isn't needed there.
    func testTheInboxTriagesBesideItsRows() throws {
        try requireIPad()
        // Landscape, where a card centred in its column stood well above the rows.
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "inbox"])
        app.launch()
        app.waitForScreen("screen.inbox", timeout: 20)
        let title = app.buttons["triage.title"]
        func shows(_ task: String) -> Bool {
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", task), object: title)
            return XCTWaiter().wait(for: [shown], timeout: 5) == .completed
        }
        XCTAssertTrue(title.waitForExistence(timeout: 10), "The card stands beside the rows")
        XCTAssertTrue(shows("Send Jun the photos from Nara"), "The first row's card is on show")
        // Details sits at the card's top; the row's button is the whole row
        // (the card's title has the same words).
        let firstRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND identifier != %@",
                                                        "Send Jun the photos from Nara", "triage.title")).firstMatch
        XCTAssertLessThan(abs(app.buttons["triage.details"].frame.minY - firstRow.frame.minY), 24,
                          "The card's top is level with the first row's")
        XCTAssertFalse(app.buttons["inbox.triage"].exists, "Beside the card, Triage one by one isn't needed")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Return the library books")).firstMatch.tap()
        XCTAssertTrue(shows("Return the library books"), "A tap on a row shows its card")
        app.buttons["triage.later"].tap()
        XCTAssertTrue(shows("Gift ideas for Mika’s birthday"), "Skip moves on to the next row")
        XCTAssertTrue(app.waitForInboxToFile(5))
        app.buttons["triage.done"].tap()
        XCTAssertTrue(shows("Send Jun the photos from Nara"), "Past the last row, the first still to triage comes")
    }

    private func expectTitle(_ title: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let field = app.textFields["detail.title"]
        let shows = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", title), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [shows], timeout: 10), .completed, "The task column shows \(title)",
                       file: file, line: line)
    }

    private func requireIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "The sidebar is an iPad layout")
    }

    private func sidebar(_ item: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "sidebar.\(item)").firstMatch
    }

    private func listShortcut(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@",
                                                               "sidebar.list.", title)).firstMatch
    }
}
