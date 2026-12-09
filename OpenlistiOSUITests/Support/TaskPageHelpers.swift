//
//  TaskPageHelpers.swift
//  OpenlistiOSUITests
//

import XCTest

extension XCUIApplication {
    /// Whether the task on show is picked for today: its page's ⋯ offers to
    /// take it off Today rather than to plan it (`PhoneTask`).
    @MainActor
    func detailIsPlannedForToday(file: StaticString = #filePath, line: UInt = #line) -> Bool {
        buttons["detail.more"].tap()
        let take = buttons["Take off Today"]
        let plan = buttons["Plan for today"]
        _ = take.waitForExistence(timeout: 3) || plan.waitForExistence(timeout: 2)
        let planned = take.exists
        dismissMenu()
        return planned
    }

    /// Whether the task on show has no day of its own: its date chip says
    /// none, or Today for a task picked for today without one.
    @MainActor
    var detailHasNoDueDate: Bool {
        let label = buttons["detail.when"].label
        return label.contains("None") || label.contains("without a date")
    }

    /// Settings' Swipe actions page, from Settings on show.
    @MainActor
    func openSwipeSettings(file: StaticString = #filePath, line: UInt = #line) {
        let row = buttons["settings.swipes"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), file: file, line: line)
        row.tap()
        waitForScreen("screen.settings.swipes", file: file, line: line)
    }
}
