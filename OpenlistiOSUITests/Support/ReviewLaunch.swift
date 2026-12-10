//
//  ReviewLaunch.swift
//  OpenlistiOSUITests
//

import Foundation
import XCTest

@MainActor
private enum ReviewLaunchState {
    static var hasResolvedInitialProcess = false
}

extension XCUIApplication {
    /// The mockups' moment, which the app's fixture is written for
    /// (OpenlistiOS/Fixtures/PhoneFixture.swift).
    static let mockupNow = "2026-09-23T10:40:00"

    /// A day of September 2026 as the Timeline and Activity name it, in
    /// the device's own order: "Wednesday 23 September", or "Wednesday,
    /// September 23" (`OLFormat.eyebrowDate`).
    static func fixtureDay(_ day: Int) -> String {
        let calendar = Calendar.current
        let date = calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: 12))!
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter.string(from: date)
    }

    /// A day of 2026 as a calendar's day names it, in the device's own
    /// order: "October 30", or "30 October".
    static func fixtureMonthDay(month: Int, day: Int) -> String {
        let calendar = Calendar.current
        let date = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("MMMMd")
        return formatter.string(from: date)
    }

    /// A deadline's day of 2026 as its chip writes it ("30 Oct"), in the
    /// device's own words (`TaskDeadline.label`).
    static func fixtureDeadlineDay(month: Int, day: Int) -> String {
        let calendar = Calendar.current
        let date = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = .current
        formatter.dateFormat = "d MMM"
        return formatter.string(from: date)
    }

    /// The date sheet's Deadline month (a `UICalendarView`).
    var deadlineCalendar: XCUIElement {
        descendants(matching: .any).matching(identifier: "dateSheet.deadlineDay").firstMatch
    }

    /// The app in a fresh review session: its own store, media and defaults,
    /// iCloud off, no system notifications, and the iPhone fixture seeded
    /// (Shared/ReviewSession.swift reads the variable in Debug builds only).
    /// `now`, an ISO 8601 date, pins the fixture's clock. The tray keeps each
    /// message until it's dismissed or replaced (`OpenlistTraysStay`), as a
    /// loaded simulator can take longer than a message's seconds to reach it.
    static func reviewSession(now: String? = mockupNow, environment: [String: String] = [:],
                              preservingSystemScene: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        if preservingSystemScene {
            // Activate resolves Xcode's prepared process without replacing it.
            // If none exists it launches with a disposable fixture. End it as
            // iOS would, so even this setup leaves SpringBoard's scene intact.
            app.launchEnvironment = ["OpenlistReviewSession": "UITest-\(UUID().uuidString)"]
            app.activate()
            app.terminateAfterGoingHome()
            ReviewLaunchState.hasResolvedInitialProcess = true
        } else {
            app.terminate()
            if !ReviewLaunchState.hasResolvedInitialProcess {
                // A fresh runner can report PID 0 for Xcode's prepared app.
                // Its first launch resolves that process. Use a disposable
                // fixture so the real session retains its initial undo step.
                app.launchEnvironment = ["OpenlistReviewSession": "UITest-\(UUID().uuidString)"]
                app.launch()
                app.terminate()
                ReviewLaunchState.hasResolvedInitialProcess = true
            }
        }
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "The previous app instance must end before configuring a review session")
        var variables = ["OpenlistReviewSession": "UITest-\(UUID().uuidString)", "OpenlistTraysStay": "1"]
        if let now { variables["OpenlistFixtureNow"] = now }
        variables.merge(environment) { _, supplied in supplied }
        app.launchEnvironment = variables
        return app
    }

    /// Used only when checking restoration of an actual background scene.
    func terminateAfterGoingHome(file: StaticString = #filePath, line: UInt = #line) {
        XCUIDevice.shared.press(.home)
        guard wait(for: .runningBackgroundSuspended, timeout: 10) || state == .runningBackground else {
            XCTFail("The app must be in the background before the system ends it", file: file, line: line)
            return
        }
        terminate()
    }

    /// A screen by its route's identifier ("screen.today"), whatever its type.
    func screen(_ identifier: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// One of the dock's buttons: "today", "lists", "calendar" or "capture".
    func dock(_ item: String) -> XCUIElement {
        buttons["dock.\(item)"]
    }

    /// The Inbox, the first card in Lists.
    func openInbox(file: StaticString = #filePath, line: UInt = #line) {
        dock("lists").tap()
        waitForScreen("screen.lists", file: file, line: line)
        buttons["lists.inbox"].tap()
        waitForScreen("screen.inbox", file: file, line: line)
    }

    /// An item of a page's ⋯ menu (`today.options`, `lists.more`,
    /// `list.options`, `inbox.more`), by its title.
    func pickFromMenu(_ menu: String, _ item: String, file: StaticString = #filePath, line: UInt = #line) {
        buttons[menu].tap()
        // The menu's item, not a button of the page under it by the same
        // name (the dock's Lists): the menu is drawn last, over the page.
        let matches = buttons.matching(NSPredicate(format: "label == %@ AND NOT (identifier BEGINSWITH 'dock.')", item))
        XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 5), "\(menu) has no \(item)", file: file, line: line)
        let choice = matches.allElementsBoundByIndex.last(where: \.isHittable) ?? matches.firstMatch
        choice.tap()
    }

    /// Waits for the Inbox's ink button to say how many captures wait:
    /// "File 6 tasks".
    @discardableResult
    func waitForInboxToFile(_ count: Int, timeout: TimeInterval = 5) -> Bool {
        let label = count == 1 ? "File 1 task" : "File \(count) tasks"
        let said = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: buttons["inbox.triage"])
        return XCTWaiter().wait(for: [said], timeout: timeout) == .completed
    }

    /// Today's hours: Calendar, then today's name, which zooms into them.
    @discardableResult
    func openHours(file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        dock("calendar").tap()
        waitForScreen("screen.calendar", file: file, line: line)
        buttons["calendar.day.0"].tap()
        return waitForScreen("screen.timeline", file: file, line: line)
    }

    /// Puts an open menu away, as a tap beside it does.
    func dismissMenu() {
        // Low and to the left, clear of the menu hung from a ⋯ at the top
        // right; the tap that puts a menu away goes no further.
        coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.85)).tap()
    }

    /// Settings, from Today's ⋯.
    func openSettings(file: StaticString = #filePath, line: UInt = #line) {
        dock("today").tap()
        waitForScreen("screen.today", file: file, line: line)
        pickFromMenu("today.options", "Settings", file: file, line: line)
        waitForScreen("screen.settings", file: file, line: line)
    }

    /// Lists' every task across lists, or back to its cards, from its ⋯.
    func showListsView(tasks: Bool, file: StaticString = #filePath, line: UInt = #line) {
        pickFromMenu("lists.more", tasks ? "All tasks" : "Lists", file: file, line: line)
    }

    /// Waits for `identifier`'s screen, failing the test with its name if it
    /// never appears.
    @discardableResult
    func waitForScreen(_ identifier: String, timeout: TimeInterval = 10,
                       file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = screen(identifier)
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "\(identifier) did not appear", file: file, line: line)
        return element
    }

    /// Waits until `identifier`'s screen has gone.
    func waitForScreenToClose(_ identifier: String, timeout: TimeInterval = 10,
                              file: StaticString = #filePath, line: UInt = #line) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: screen(identifier))
        guard XCTWaiter().wait(for: [gone], timeout: timeout) != .completed else { return }
        // A dismissed sheet can linger in the accessibility tree after it has
        // left the screen (a CI recording showed Today while Capture still
        // "existed" ten seconds on); what can't be touched has closed.
        XCTAssertFalse(screen(identifier).isHittable, "\(identifier) is still open", file: file, line: line)
    }

    /// Puts the tray's message away with a swipe down, as a person would
    /// when it covers what they want next: in UI tests a message stays until
    /// it's dismissed (`OpenlistTraysStay`).
    func dismissTray(file: StaticString = #filePath, line: UInt = #line) {
        // The tray is an "Other"; the dock's Inbox symbol is named "tray" too.
        let trays = otherElements.matching(identifier: "tray")
        guard let tray = trays.allElementsBoundByIndex.last(where: \.isHittable) else {
            return XCTFail("No tray message to put away", file: file, line: line)
        }
        let start = tray.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 80)))
        XCTAssertTrue(trays.firstMatch.waitForNonExistence(timeout: 5), "The tray's message is still up", file: file, line: line)
    }
}
