//
//  ShellUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// The shell every feature plugs into: the dock's tabs, Capture from the +,
/// and Settings from Today.
final class ShellUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Five places in the dock, the + for a new
    /// task, and Settings from Today's ⋯.
    @MainActor
    func testTabsCaptureAndSettings() {
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)

        let middle = app.dock("capture").frame.midY
        var last: CGRect?
        for place in ["today", "upcoming", "inbox", "calendar", "lists"] {
            let button = app.dock(place)
            XCTAssertTrue(button.isHittable)
            let frame = button.frame
            if let last { XCTAssertEqual(last.maxX, frame.minX, accuracy: 1, "Adjacent dock buttons") }
            last = frame
            XCTAssertGreaterThanOrEqual(frame.width, 44)
            XCTAssertGreaterThanOrEqual(frame.height, 44)
            XCTAssertEqual(frame.midY, middle, accuracy: 1, "The selected well stays centred beside +")
        }
        XCTAssertEqual(app.dock("capture").label, "New task")
        app.openInbox()
        XCTAssertTrue(app.dock("inbox").isSelected)
        XCTAssertFalse(app.dock("today").isSelected)
        app.dock("upcoming").tap()
        app.waitForScreen("screen.upcoming")
        XCTAssertTrue(app.dock("upcoming").isSelected)
        app.dock("calendar").tap()
        app.waitForScreen("screen.calendar")
        XCTAssertTrue(app.dock("calendar").isSelected)
        XCTAssertFalse(app.dock("today").isSelected)
        app.dock("lists").tap()
        app.waitForScreen("screen.lists")
        XCTAssertTrue(app.dock("lists").isSelected)

        app.dock("today").tap()
        app.waitForScreen("screen.today")
        // Today's "to file" files them one by one, over Today.
        app.buttons["today.toFile"].tap()
        app.waitForScreen("screen.triage")
        app.buttons["triage.close"].tap()
        app.waitForScreenToClose("screen.triage")
        app.waitForScreen("screen.today")

        app.dock("capture").tap()
        app.waitForScreen("screen.capture")
        app.swipeCaptureDown()
        app.waitForScreenToClose("screen.capture")

        app.openSettings()
        app.buttons["settings.trash"].tap()
        app.waitForScreen("screen.trash")
        app.buttons["Back to Settings"].tap()
        app.waitForScreen("screen.settings")
        app.pageBarButton("settings.done").tap()
        app.waitForScreenToClose("screen.settings")
        app.waitForScreen("screen.today")
    }

    /// Changing tabs in quick succession keeps the last one interactive.
    /// A visit to another tab must leave Calendar's selection in place.
    @MainActor
    func testSwitchingTabsKeepsTheSelectedDay() {
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 30)
        let calendar = app.dock("calendar")
        let dockFrame = calendar.frame
        app.withoutAnimationWait {
            let start = Date()
            calendar.tap()
            frames("dock-to-calendar", since: start, for: 0.6)
        }
        app.waitForScreen("screen.calendar")
        let friday = app.buttons["calendar.date.2"]
        XCTAssertEqual(friday.label, XCUIApplication.fixtureDay(25))
        XCTAssertGreaterThanOrEqual(friday.frame.width, 44)
        XCTAssertGreaterThanOrEqual(friday.frame.height, 44)
        friday.tap()
        app.waitForScreen("screen.timeline")
        app.withoutAnimationWait {
            for tab in ["lists", "today", "inbox"] { app.dock(tab).tap() }
            let start = Date()
            calendar.tap()
            frames("dock-back-to-calendar", since: start, for: 0.6)
        }
        XCTAssertTrue(calendar.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertEqual(calendar.frame, dockFrame)
        XCTAssertTrue(friday.wait(for: \.isSelected, toEqual: true, timeout: 5))
        app.buttons["timeline.days"].tap()
        app.waitForScreen("screen.calendar")
        XCTAssertTrue(friday.isSelected)
    }

    /// Typing on a screen with the dock, such as Find, puts the dock behind
    /// the keyboard, as a tab bar goes, and the tray above the keyboard; the
    /// dock is back once the keyboard goes.
    @MainActor
    func testTheDockGoesBehindTheKeyboard() throws {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "find:",
                                                              "OpenlistShowTray": "Restored to Home"])
        app.launch()
        app.waitForScreen("screen.find", timeout: 20)
        let tray = app.screen("tray")
        XCTAssertTrue(tray.waitForExistence(timeout: 5))
        app.textFields.firstMatch.tap()
        let keyboard = app.keyboards.firstMatch
        guard keyboard.waitForExistence(timeout: 5) else {
            throw XCTSkip("A hardware keyboard is connected, so the software keyboard never shows")
        }
        XCTAssertTrue(app.dock("capture").waitForNonExistence(timeout: 5), "The dock stayed with the keyboard up")
        XCTAssertLessThanOrEqual(tray.frame.maxY, keyboard.frame.minY + 1, "The tray went behind the keyboard")
        app.buttons["Back to Lists"].tap()
        app.waitForScreen("screen.lists")
        XCTAssertTrue(app.dock("capture").waitForExistence(timeout: 5))
    }

    /// Leave a cold Inbox launch for Today, then navigate into a list and a task.
    @MainActor
    func testListPageAndTaskDetail() {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "inbox"])
        app.launch()
        app.waitForScreen("screen.inbox", timeout: 20)
        app.dock("today").tap()
        app.waitForScreen("screen.today")
        app.dock("lists").tap()
        app.waitForScreen("screen.lists")

        // The design's top bar hides the navigation bar; the edge swipe still goes back.
        app.buttons["Weekend in Kyoto"].firstMatch.tap()
        app.waitForScreen("screen.list")
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 2, dy: 0))
        edge.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)),
                   withVelocity: XCUIGestureVelocity(rawValue: 1200), thenHoldForDuration: 0)
        app.waitForScreen("screen.lists")

        app.dock("today").tap()
        app.buttons["Close out Q2 retro actions"].tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertFalse(app.dock("today").exists)
        app.buttons["Back to Today"].tap()
        app.waitForScreen("screen.today")
        XCTAssertTrue(app.dock("today").exists)
    }
}
