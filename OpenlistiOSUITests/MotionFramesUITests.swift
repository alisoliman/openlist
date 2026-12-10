//
//  MotionFramesUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// Frame sequences of the motion PLAN.md asks to be checked on the running
/// app, saved as PNGs named by the milliseconds since the gesture, for
/// `build/motion/`. Skipped unless `OPENLIST_MOTION_DIR` names a folder in
/// the runner's environment (`TEST_RUNNER_OPENLIST_MOTION_DIR` through
/// xcodebuild), so the suite's runs pass over it.
@MainActor
final class MotionFramesUITests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        let path = ProcessInfo.processInfo.environment["OPENLIST_MOTION_DIR"] ?? ""
        try XCTSkipIf(path.isEmpty, "Motion frames are taken only when asked for")
        folder = URL(fileURLWithPath: path)
        continueAfterFailure = false
    }

    /// A lifted row put down by its menu's Tmrw: the menu and card leave
    /// before the row moves off Today, with nothing drawn over the rows.
    func testLiftedRowPutDownAfterTomorrow() throws {
        let app = launch()
        let row = app.buttons["Order new water filters"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 1)
        XCTAssertTrue(app.screen("lift").waitForExistence(timeout: 5))
        let start = Date()
        app.buttons["lift.tmrw"].tap()
        frames("lift-tomorrow", since: start, for: 2.0)
    }

    /// A tick with Done today open: after its undo window the row goes into
    /// the open section without a pause.
    func testFinishingIntoAnOpenDoneToday() throws {
        let app = launch()
        let fold = app.buttons["today.done"]
        for _ in 0..<4 where !(fold.exists && fold.isHittable) { app.swipeUp() }
        fold.tap()
        let tick = app.buttons["Complete Order new water filters"]
        for _ in 0..<4 where !(tick.exists && tick.isHittable) { app.swipeDown() }
        XCTAssertTrue(tick.waitForExistence(timeout: 5))
        let start = Date()
        tick.tap()
        // The undo window, then its end and the landing.
        Thread.sleep(forTimeInterval: 4.4)
        frames("complete-done-open", since: start, for: 3.0)
    }

    /// The + held and dragged between two rows: the rows below make way for
    /// the gap, and keep it while New task is up.
    func testPlusDroppedBetweenRows() throws {
        let app = launch()
        let plus = app.buttons["dock.capture"]
        // High on the page, so the gap and the rows under it show above
        // New task's sheet.
        let above = app.buttons["Close out Q2 retro actions"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10) && above.waitForExistence(timeout: 5))
        let start = Date()
        let target = above.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1.0))
        plus.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.7, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 1.2)
        frames("plus-drop", since: start, for: 2.0)
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        return app
    }

    /// Screenshots as fast as the simulator gives them, for `duration`
    /// seconds, each named by its milliseconds since `start`.
    private func frames(_ name: String, since start: Date, for duration: TimeInterval) {
        let directory = folder.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let end = Date().addingTimeInterval(duration)
        while Date() < end {
            let shot = XCUIScreen.main.screenshot()
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            try? shot.pngRepresentation.write(to: directory.appendingPathComponent(String(format: "%05d.png", ms)))
        }
    }
}
