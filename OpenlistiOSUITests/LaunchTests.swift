//
//  LaunchTests.swift
//  OpenlistiOSUITests
//

import XCTest

final class LaunchTests: XCTestCase {
    /// A review session launches straight into Today, with its dock.
    @MainActor
    func testLaunchesIntoToday() {
        let app = XCUIApplication.reviewSession()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        app.waitForScreen("screen.today", timeout: 20)
        XCTAssertTrue(app.dock("today").isSelected)
        XCTAssertTrue(app.dock("lists").exists && app.dock("calendar").exists)
        // Today's tab is the day's ring, and the Inbox's captures wait in
        // Today's "to file".
        XCTAssertTrue((app.dock("today").value as? String)?.hasSuffix("% done") == true)
        XCTAssertEqual(app.buttons["today.toFile"].label, "6 tasks to file")
    }
}
