import XCTest

@MainActor
final class VoiceCaptureUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testTapOpensOnlyAnEmptyTypedDraftWithKeyboard() {
        let app = launch()
        app.dock("capture").tap()
        app.waitForScreen("screen.capture")
        XCTAssertTrue(app.textViews["capture.field"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["capture.voiceDone"].exists)
        XCTAssertFalse(app.screen("screen.capture").buttons["Add"].isEnabled)
        app.screen("screen.capture").buttons["Cancel"].tap()
        assertInboxCount(6, app: app)
    }

    func testLongPressStartsListeningAndReleaseDoesNotTapOrStop() {
        let app = launch()
        app.dock("capture").press(forDuration: 0.7)
        app.waitForScreen("screen.capture")
        XCTAssertTrue(app.buttons["capture.voiceDone"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["capture.voiceDone"].label, "Done")
        XCTAssertTrue(app.staticTexts["Listening · pause when you’re done"].exists)
        XCTAssertFalse(app.textViews["capture.field"].exists)
        XCTAssertFalse(app.buttons["Say Tasks"].exists)
        app.buttons["capture.voiceDone"].tap()
        XCTAssertTrue(app.textViews["capture.field"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews["capture.field"].value as? String, "Water the ferns")
        app.discardCapture()
        assertInboxCount(6, app: app)
    }

    func testAutomaticSaveUsesNormalFeedbackAndUndo() {
        let app = launch(route: "settings", transcript: "Water the ferns\nBuy compost")
        chooseAutomaticSave(app)
        app.buttons["settings.done"].tap()
        app.waitForScreenToClose("screen.settings")
        assertInboxCount(6, app: app)
        app.dock("capture").press(forDuration: 0.7)
        XCTAssertTrue(app.buttons["capture.voiceDone"].waitForExistence(timeout: 5))
        app.buttons["capture.voiceDone"].tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.waitForInboxToFile(8))
        XCTAssertTrue(app.buttons["Water the ferns"].exists)
        XCTAssertTrue(app.buttons["Buy compost"].exists)
        XCTAssertTrue(app.buttons["tray.action"].waitForExistence(timeout: 5))
        app.buttons["tray.action"].tap()
        XCTAssertTrue(app.waitForInboxToFile(6))
        XCTAssertFalse(app.buttons["Water the ferns"].exists)
        XCTAssertFalse(app.buttons["Buy compost"].exists)
    }

    func testUndoToastDoesNotBlockImmediateTabChange() {
        let app = launch(route: "settings", transcript: "Water the ferns\nBuy compost")
        chooseAutomaticSave(app)
        app.buttons["settings.done"].tap()
        app.waitForScreenToClose("screen.settings")
        app.dock("capture").press(forDuration: 0.7)
        XCTAssertTrue(app.buttons["capture.voiceDone"].waitForExistence(timeout: 5))
        app.buttons["capture.voiceDone"].tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.buttons["tray.action"].waitForExistence(timeout: 5))
        app.buttons["tray.action"].tap()
        // No delay: the outgoing toast must not catch the next dock tap.
        assertInboxCount(6, app: app)
        XCTAssertFalse(app.buttons["Water the ferns"].exists)
        XCTAssertFalse(app.buttons["Buy compost"].exists)
    }

    func testAutomaticSaveOneTaskOnlyOnce() {
        let app = launch(route: "settings")
        chooseAutomaticSave(app)
        app.buttons["settings.done"].tap()
        app.waitForScreenToClose("screen.settings")
        app.dock("capture").press(forDuration: 0.7)
        XCTAssertTrue(app.buttons["capture.voiceDone"].waitForExistence(timeout: 5))
        app.buttons["capture.voiceDone"].tap()
        app.waitForScreenToClose("screen.capture")
        assertInboxCount(7, app: app)
        XCTAssertEqual(app.buttons.matching(identifier: "Water the ferns").count, 1)
        app.dock("capture").tap()
        XCTAssertTrue(app.textViews["capture.field"].waitForExistence(timeout: 5))
        app.screen("screen.capture").buttons["Cancel"].tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.waitForInboxToFile(7))
    }

    func testReviewMultipleTasksDoesNotSaveBeforeAdd() {
        let app = launch(transcript: "Water the ferns\nBuy compost")
        app.dock("capture").press(forDuration: 0.7)
        XCTAssertTrue(app.buttons["capture.voiceDone"].waitForExistence(timeout: 5))
        app.buttons["capture.voiceDone"].tap()
        XCTAssertTrue(app.screen("capture.heard").waitForExistence(timeout: 5))
        XCTAssertTrue(app.screen("screen.capture").buttons["Add 2"].isEnabled)
        app.discardCapture()
        assertInboxCount(6, app: app)
    }

    func testNoSpeechDoesNotSaveInAutomaticMode() {
        let app = launch(route: "settings", transcript: "")
        chooseAutomaticSave(app)
        app.buttons["settings.done"].tap()
        app.waitForScreenToClose("screen.settings")
        app.dock("capture").press(forDuration: 0.7)
        XCTAssertTrue(app.buttons["capture.voiceDone"].waitForExistence(timeout: 5))
        app.buttons["capture.voiceDone"].tap()
        XCTAssertTrue(app.textViews["capture.field"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.screen("screen.capture").buttons["Add"].isEnabled)
        app.screen("screen.capture").buttons["Cancel"].tap()
        assertInboxCount(6, app: app)
    }

    func testAutomaticSaveSettingDoesNotSaveATypedDraft() {
        let app = launch(route: "settings")
        chooseAutomaticSave(app)
        app.buttons["settings.done"].tap()
        app.waitForScreenToClose("screen.settings")
        app.dock("capture").tap()
        let field = app.textViews["capture.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.type("Keep typing this task", into: field)
        app.buttons["capture.voice"].tap()
        app.buttons["capture.voiceDone"].tap()
        XCTAssertTrue(app.screen("capture.heard").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Your typed draft is kept. Add these tasks, then continue typing."].exists)
        app.screen("screen.capture").buttons["Add"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Keep typing this task")
        app.discardCapture()
        assertInboxCount(7, app: app)
        XCTAssertTrue(app.buttons["Water the ferns"].exists)
        XCTAssertFalse(app.buttons["Keep typing this task"].exists)
    }

    func testCancelWhileListeningNeverSavesInAutomaticMode() {
        let app = launch(route: "settings")
        chooseAutomaticSave(app)
        app.buttons["settings.done"].tap()
        app.waitForScreenToClose("screen.settings")
        app.dock("capture").press(forDuration: 0.7)
        XCTAssertTrue(app.buttons["capture.voiceDone"].waitForExistence(timeout: 5))
        app.screen("screen.capture").buttons["Cancel"].tap()
        app.waitForScreenToClose("screen.capture")
        assertInboxCount(6, app: app)
    }

    func testVoicePreferenceSurvivesRelaunch() {
        let app = launch(route: "settings")
        chooseAutomaticSave(app)
        app.launch()
        app.waitForScreen("screen.settings")
        XCTAssertEqual(app.switches["settings.afterVoiceCapture"].value as? String, "1")
    }

    private func launch(route: String = "today", transcript: String = "Water the ferns") -> XCUIApplication {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": route, "OpenlistVoiceFixture": transcript])
        app.launch()
        app.waitForScreen("screen.\(route)", timeout: 20)
        return app
    }

    private func chooseAutomaticSave(_ app: XCUIApplication) {
        // Settings' Auto-save voice tasks switch.
        let save = app.switches["settings.afterVoiceCapture"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        if save.value as? String != "1" { save.tap() }
    }

    /// The Inbox's ink button names how many captures wait: "File 7 tasks".
    private func assertInboxCount(_ count: Int, app: XCUIApplication) {
        app.openInbox()
        let file = app.buttons["inbox.triage"]
        XCTAssertTrue(file.waitForExistence(timeout: 5))
        XCTAssertEqual(file.label, count == 1 ? "File 1 task" : "File \(count) tasks")
    }
}
