//
//  MotionFramesUITests.swift
//  OpenlistiOSUITests
//

import UIKit
import XCTest

/// Frame sequences of the motion DESIGN.md asks to be checked on the running
/// app, saved as PNGs named by the milliseconds since the gesture, for
/// `build/motion/`. Skipped unless `OPENLIST_MOTION_DIR` names a folder in
/// the runner's environment (`TEST_RUNNER_OPENLIST_MOTION_DIR` through
/// xcodebuild), so the suite's runs pass over it.
@MainActor
final class MotionFramesUITests: XCTestCase {
    @MainActor
    override func setUp() async throws {
        try await super.setUp()
        let path = ProcessInfo.processInfo.environment["OPENLIST_MOTION_DIR"] ?? ""
        try XCTSkipIf(path.isEmpty, "Motion frames are taken only when asked for")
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

    /// On an iPad's sidebar layout: ⋯ → Select tasks brings the select bar
    /// up over the main column as the + shrinks away, and Done reverses it;
    /// with Reduce Motion the two cross-fade.
    func testPadSelectBarAndPlus() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "The sidebar is an iPad layout")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for reduces in [false, true] {
            let app = launch(reducesMotion: reduces)
            let name = reduces ? "pad-select-reduce-motion" : "pad-select"
            app.buttons["today.options"].tap()
            let select = app.buttons["Select tasks"].firstMatch
            XCTAssertTrue(select.waitForExistence(timeout: 5))
            var start = Date()
            select.tap()
            frames("\(name)-in", since: start, for: 1.0)
            start = Date()
            app.buttons["select.done"].firstMatch.tap()
            frames("\(name)-out", since: start, for: 1.0)
        }
    }

    /// First launch: the ring fills to two thirds and the lines rise in one
    /// after another; Start hands over to Today. With Reduce Motion, fades.
    func testWelcomeAppearsAndHandsOver() throws {
        for reduces in [false, true] {
            let suffix = reduces ? "-reduce-motion" : ""
            let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "welcome"])
            if reduces { app.launchArguments += ["-settings.reducesMotion", "YES"] }
            app.launch()
            let start = Date()
            frames("welcome-in\(suffix)", since: start, for: 2.0)
            XCTAssertTrue(app.buttons["welcome.start"].waitForExistence(timeout: 10))
            let tap = Date()
            app.buttons["welcome.start"].tap()
            frames("welcome-start\(suffix)", since: tap, for: 1.0)
        }
    }

    /// The day's last task finished: after its undo window it slides away,
    /// and All done's ring fills as its words rise in.
    func testAllDoneFillsAsTheLastTaskFinishes() throws {
        for reduces in [false, true] {
            let app = launch(route: "all-done:last", reducesMotion: reduces)
            let tick = app.buttons["Complete Pay the ryokan deposit"]
            XCTAssertTrue(tick.waitForExistence(timeout: 10))
            let start = Date()
            tick.tap()
            Thread.sleep(forTimeInterval: 4.2)
            frames(reduces ? "all-done-reduce-motion" : "all-done", since: start, for: 2.5)
        }
    }

    /// New list: the sheet comes up over the keyboard, the ring under a
    /// picked colour slides to it, and ✓ fills once there's a name; the
    /// empty list it opens fades its row and words in.
    func testNewListAndTheEmptyListItOpens() throws {
        for reduces in [false, true] {
            let suffix = reduces ? "-reduce-motion" : ""
            let app = launch(route: "lists", reducesMotion: reduces, screen: "screen.lists")
            var start = Date()
            app.buttons["lists.new"].tap()
            frames("new-list-in\(suffix)", since: start, for: 1.0)
            let name = app.textFields["newList.name"]
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            name.typeText("Garden")
            start = Date()
            app.buttons["newList.colour.pink"].tap()
            frames("new-list-colour\(suffix)", since: start, for: 0.8)
            start = Date()
            app.buttons["newList.create"].tap()
            frames("empty-list-in\(suffix)", since: start, for: 1.5)
        }
    }

    // MARK: When things don't work (MacStates)

    /// "Changed on two devices" rising on Today, a version picked (the
    /// ring fills), then Keep selected settling it; and with Reduce Motion.
    func testConflictPickedAndKept() throws {
        for reduces in [false, true] {
            let app = launch(reducesMotion: reduces, environment: ["OpenlistOpenRoute": "conflict"], screen: "states.conflict")
            let suffix = reduces ? "-reduce-motion" : ""
            let start = Date()
            app.buttons["states.conflict.local"].tap()
            frames("states-conflict-pick" + suffix, since: start, for: 1.0)
            let kept = Date()
            app.buttons["states.conflict.keep"].tap()
            frames("states-conflict-keep" + suffix, since: kept, for: 1.6)
        }
    }

    /// The + held with the microphone off: "Openlist can't hear you" rises
    /// in Voice's place; and with Reduce Motion.
    func testMicrophoneOffRises() throws {
        for reduces in [false, true] {
            let app = launch(reducesMotion: reduces, environment: ["OpenlistMicrophone": "off"])
            let start = Date()
            app.buttons["dock.capture"].press(forDuration: 0.9)
            frames("states-mic-off" + (reduces ? "-reduce-motion" : ""), since: start, for: 1.6)
        }
    }

    /// The Calendar before it's allowed: the grey blocks settle in one after
    /// another; with Reduce Motion they fade.
    func testCalendarBlocksSettle() throws {
        for reduces in [false, true] {
            let app = launch(reducesMotion: reduces, environment: ["OpenlistReviewMeetings": "NO", "OpenlistOpenRoute": "lists"],
                             screen: "screen.lists")
            let start = Date()
            app.dock("calendar").tap()
            frames("states-calendar" + (reduces ? "-reduce-motion" : ""), since: start, for: 1.4)
        }
    }

    private func launch(route: String? = nil, reducesMotion: Bool = false, environment: [String: String] = [:],
                        screen: String = "screen.today") -> XCUIApplication {
        var environment = environment
        if let route { environment["OpenlistOpenRoute"] = route }
        let app = XCUIApplication.reviewSession(environment: environment)
        if reducesMotion { app.launchArguments += ["-settings.reducesMotion", "YES"] }
        app.launch()
        app.waitForScreen(screen, timeout: 45)
        return app
    }
}

@MainActor
extension XCTestCase {
    /// Screenshots as fast as the simulator gives them, for `duration`
    /// seconds, each named by its milliseconds since `start`.
    func frames(_ name: String, since start: Date, for duration: TimeInterval) {
        guard let path = ProcessInfo.processInfo.environment["OPENLIST_MOTION_DIR"], !path.isEmpty else { return }
        let directory = URL(fileURLWithPath: path).appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let end = Date().addingTimeInterval(duration)
        while Date() < end {
            let shot = XCUIScreen.main.screenshot()
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            try? shot.pngRepresentation.write(to: directory.appendingPathComponent(String(format: "%05d.png", ms)))
        }
    }
}
