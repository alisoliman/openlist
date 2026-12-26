import XCTest

/// Sample libraries opt into a local agent. No interactive sign-in, paid
/// calls or host credentials are necessary on a developer Mac or on CI.
final class HandoffUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func openTask(_ mode: String = "connected") -> XCUIApplication {
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistOpenRoute": "task:Book the ryokan", "OpenlistReviewHandoff": mode,
        ])
        app.launch()
        app.waitForScreen("screen.taskDetail", timeout: 45)
        return app
    }

    @MainActor
    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testReviewAndUndoChecklist() {
        let app = openTask()
        let launch = app.buttons["detail.handoff"]
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        snapshot("handoff-task")
        launch.tap()
        let send = app.buttons["handoff.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        XCTAssertTrue(send.isEnabled)
        snapshot("handoff-compose")
        send.tap()
        let status = app.buttons["detail.handoffStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        status.tap()
        let include = app.buttons["handoff.include.1"]
        XCTAssertTrue(include.waitForExistence(timeout: 12))
        include.tap()
        app.buttons["handoff.asTasks"].tap()
        let save = app.buttons["handoff.apply"]
        XCTAssertEqual(save.label, "Add 3 tasks")
        app.buttons["handoff.close"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        snapshot("handoff-ready")
        status.tap()
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertEqual(save.label, "Add 3 tasks")
        app.buttons["handoff.asSteps"].tap()
        XCTAssertEqual(save.label, "Add 3 steps")
        snapshot("handoff-checklist")
        save.tap()
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        let steps = app.descendants(matching: .any)["detail.steps"]
        XCTAssertEqual(steps.label, "Steps, 1 of 6 done")
        app.buttons["tray.action"].tap()
        XCTAssertEqual(steps.label, "Steps, 1 of 3 done")
    }

    @MainActor
    func testResearchSourcesAndUndo() {
        let app = openTask()
        app.buttons["detail.handoff"].tap()
        app.buttons["handoff.research"].tap()
        snapshot("handoff-research")
        app.buttons["handoff.send"].tap()
        XCTAssertTrue(app.buttons["detail.handoffStatus"].waitForExistence(timeout: 10))
        app.buttons["detail.handoffStatus"].tap()
        let source = app.descendants(matching: .any)["handoff.source.0"]
        XCTAssertTrue(source.waitForExistence(timeout: 12))
        snapshot("handoff-sources")
        app.buttons["handoff.apply"].tap()
        XCTAssertTrue(app.buttons["tray.action"].waitForExistence(timeout: 10))
        app.buttons["tray.action"].tap()
        XCTAssertTrue(app.buttons["detail.handoff"].exists)
    }

    @MainActor
    func testCancelHandOffAndDefaultOff() {
        let app = openTask("off")
        XCTAssertFalse(app.buttons["detail.handoff"].exists)
        let active = openTask("slow")
        active.buttons["detail.handoff"].tap()
        active.buttons["handoff.send"].tap()
        active.buttons["detail.handoffStatus"].tap()
        XCTAssertTrue(active.buttons["handoff.stop"].waitForExistence(timeout: 10))
        active.buttons["handoff.stop"].tap()
        XCTAssertTrue(active.buttons["detail.handoff"].waitForExistence(timeout: 10))
        XCTAssertFalse(active.buttons["detail.handoffStatus"].exists)
    }
}
