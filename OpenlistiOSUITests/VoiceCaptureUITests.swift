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
        XCTAssertFalse(app.screen("screen.voice").exists)
        XCTAssertFalse(app.buttons["capture.add"].isEnabled, "The ✓ fills only once there's something to add")
        app.swipeCaptureDown()
        app.waitForScreenToClose("screen.capture")
        assertInboxCount(6, app: app)
    }

    /// Holding the + and letting go in place listens (`PhoneVoice`): the
    /// page says Listening and shows the words; nothing is added until Add.
    func testHoldingThePlusListensAndAddsOnAdd() {
        let app = launch()
        app.dock("capture").press(forDuration: 0.7)
        let voice = app.waitForScreen("screen.voice")
        XCTAssertTrue(app.screen("voice.status").label.contains("Listening"))
        XCTAssertTrue(app.screen("voice.transcript").label.contains("Water the ferns"))
        XCTAssertFalse(app.screen("screen.capture").exists, "Holding doesn't open the typed task too")
        let add = voice.buttons["voice.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertEqual(add.label, "Add task")
        // Pressed twice in a hurry, it adds once.
        add.doubleTap()
        app.waitForScreenToClose("screen.voice")
        XCTAssertTrue(app.buttons["tray.action"].waitForExistence(timeout: 5))
        assertInboxCount(7, app: app)
        XCTAssertEqual(app.buttons.matching(identifier: "Water the ferns").count, 1)
    }

    /// Said with its steps and a note, the preview shows them, each
    /// removable, and Add makes the task, its steps and its note.
    func testATaskSaidWithStepsAndANote() {
        let app = launch(transcript: "Plan the Lisbon trip: book flights, find a place in Alfama, check my passport. And note that Manar wants a window seat.")
        app.dock("capture").press(forDuration: 0.7)
        let voice = app.waitForScreen("screen.voice")
        XCTAssertTrue(app.screen("voice.task").waitForExistence(timeout: 5))
        for step in ["Book flights", "Find a place in Alfama", "Check my passport"] {
            XCTAssertTrue(app.staticTexts[step].exists, "The preview shows the step \(step)")
        }
        XCTAssertTrue(app.screen("voice.note").exists)
        XCTAssertEqual(voice.buttons["voice.add"].label, "Add task, 3 steps and note")
        voice.buttons["Remove step “Check my passport”"].tap()
        XCTAssertTrue(voice.buttons["voice.add"].label == "Add task, 2 steps and note")
        voice.buttons["voice.add"].tap()
        app.waitForScreenToClose("screen.voice")
        XCTAssertTrue(app.screen("tray").staticTexts["Added a task, 2 steps and a note to Inbox"].waitForExistence(timeout: 5))
        app.openInbox()
        app.buttons["Plan the Lisbon trip"].tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(app.buttons["Book flights"].waitForExistence(timeout: 5) || app.staticTexts["Book flights"].exists)
    }

    func testAutomaticSaveUsesNormalFeedbackAndUndo() {
        let app = launch(route: "settings", transcript: "Water the ferns\nBuy compost")
        chooseAutomaticSave(app)
        app.buttons["settings.done"].tap()
        app.waitForScreenToClose("screen.settings")
        assertInboxCount(6, app: app)
        app.dock("capture").press(forDuration: 0.7)
        let voice = app.waitForScreen("screen.voice")
        voice.buttons["voice.stop"].tap()
        app.waitForScreenToClose("screen.voice")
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
        app.waitForScreen("screen.voice").buttons["voice.stop"].tap()
        app.waitForScreenToClose("screen.voice")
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
        app.waitForScreen("screen.voice").buttons["voice.stop"].tap()
        app.waitForScreenToClose("screen.voice")
        assertInboxCount(7, app: app)
        XCTAssertEqual(app.buttons.matching(identifier: "Water the ferns").count, 1)
        app.dock("capture").tap()
        XCTAssertTrue(app.textViews["capture.field"].waitForExistence(timeout: 5))
        app.swipeCaptureDown()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.waitForInboxToFile(7))
    }

    func testReviewMultipleTasksDoesNotSaveBeforeAdd() {
        let app = launch(transcript: "Water the ferns\nBuy compost")
        app.dock("capture").press(forDuration: 0.7)
        let voice = app.waitForScreen("screen.voice")
        voice.buttons["voice.stop"].tap()
        let add = voice.buttons["voice.add"]
        let two = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Add 2 tasks'"), object: add)
        XCTAssertEqual(XCTWaiter().wait(for: [two], timeout: 5), .completed, "Each task heard waits for Add")
        voice.buttons["voice.cancel"].tap()
        app.waitForScreenToClose("screen.voice")
        assertInboxCount(6, app: app)
    }

    func testNoSpeechDoesNotSaveInAutomaticMode() {
        let app = launch(route: "settings", transcript: "")
        chooseAutomaticSave(app)
        app.buttons["settings.done"].tap()
        app.waitForScreenToClose("screen.settings")
        app.dock("capture").press(forDuration: 0.7)
        let voice = app.waitForScreen("screen.voice")
        voice.buttons["voice.stop"].tap()
        XCTAssertTrue(app.screen("voice.failure").waitForExistence(timeout: 5))
        XCTAssertFalse(voice.buttons["voice.add"].isEnabled)
        voice.buttons["voice.cancel"].tap()
        app.waitForScreenToClose("screen.voice")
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
        app.waitForScreen("screen.voice").buttons["voice.stop"].tap()
        app.waitForScreenToClose("screen.voice")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Keep typing this task", "What's typed is kept")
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
        app.waitForScreen("screen.voice").buttons["voice.cancel"].tap()
        app.waitForScreenToClose("screen.voice")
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
