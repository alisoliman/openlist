import XCTest

/// Sample libraries opt into a local agent. No interactive sign-in, paid
/// calls or host credentials are necessary on a developer Mac or on CI.
final class HandoffUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func openTask(_ mode: String = "connected", largeText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistOpenRoute": "task:Book the ryokan", "OpenlistReviewHandoff": mode,
        ])
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        app.waitForScreen("screen.taskDetail", timeout: 45)
        return app
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor
    func testConnectAndTurnOffInSettings() {
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistOpenRoute": "settings", "OpenlistReviewHandoff": "off",
        ])
        app.launch()
        app.waitForScreen("screen.settings", timeout: 45)
        let toggle = app.switches["settings.chatgpt"]
        reveal(toggle, in: app)
        XCTAssertEqual(toggle.value as? String, "0")
        let signIn = app.buttons["chatgpt.continue"]
        XCTAssertFalse(signIn.exists)
        toggle.tap()
        reveal(signIn, in: app)
        snapshot("handoff-connect")
        signIn.tap()
        let welcome = app.buttons["Got it"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        welcome.tap()
        let account = app.buttons["chatgpt.accounts"]
        XCTAssertTrue(account.waitForExistence(timeout: 10))
        XCTAssertFalse(signIn.exists)
        let suggestions = app.switches["settings.handoffSuggestions"]
        reveal(suggestions, in: app)
        XCTAssertEqual(suggestions.value as? String, "0")
        suggestions.tap()
        XCTAssertEqual(suggestions.value as? String, "1")
        suggestions.tap()
        XCTAssertEqual(app.switches["settings.handoffAlerts"].value as? String, "0")
        if !toggle.isHittable { app.swipeDown() }
        toggle.tap()
        let disconnect = app.buttons["Turn off and sign out"]
        XCTAssertTrue(disconnect.waitForExistence(timeout: 10))
        disconnect.tap()
        XCTAssertTrue(account.waitForNonExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "0")
    }

    @MainActor
    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testClarificationsSurviveClosingAndReturnToReview() {
        let app = openTask()
        app.buttons["detail.handoff"].tap()
        let suggest = app.buttons["handoff.suggest"]
        XCTAssertTrue(suggest.waitForExistence(timeout: 10))
        suggest.tap()
        let guests = app.buttons["Two of us"]
        XCTAssertTrue(guests.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["handoff.send"].isEnabled)
        XCTAssertTrue(app.staticTexts["handoff.searchNotice"].exists)
        guests.tap()
        XCTAssertTrue(guests.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertFalse(app.buttons["Family"].exists, "The chosen party folds into the question")
        guests.tap()
        XCTAssertTrue(app.buttons["Family"].waitForExistence(timeout: 5))
        guests.tap()
        XCTAssertFalse(app.buttons["Family"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["handoff.nextQuestion"].exists)
        XCTAssertTrue(app.buttons["handoff.options"].exists)
        let nights = app.descendants(matching: .any)["handoff.nights"]
        XCTAssertTrue(nights.exists)
        snapshot("handoff-essentials")
        XCTAssertFalse(app.buttons["handoff.send"].isEnabled)
        let checkIn = app.buttons["handoff.date.Check in"]
        if !checkIn.isHittable { app.swipeDown() }
        checkIn.tap()
        let useDate = app.buttons["handoff.date.confirm"]
        XCTAssertTrue(useDate.waitForExistence(timeout: 10))
        let tomorrow = app.buttons["dateSheet.day.1"]
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["dateSheet.previous"].isEnabled, "A stay can't start last month")
        tomorrow.tap()
        XCTAssertTrue(tomorrow.isSelected)
        snapshot("handoff-check-in")
        useDate.tap()
        let checkOut = app.buttons["handoff.date.Check out"]
        XCTAssertTrue(checkOut.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.buttons["handoff.send"].isEnabled, "An arrival alone is not a stay")
        checkOut.tap()
        let end = app.buttons["dateSheet.day.4"]
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        XCTAssertFalse(tomorrow.isEnabled, "Check-out must be after check-in")
        end.tap()
        useDate.tap()
        XCTAssertTrue(checkOut.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(nights.value as? String, "3")
        let originalEnd = checkOut.value as? String
        checkOut.tap()
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        XCTAssertTrue(end.isSelected, "Three nights from tomorrow")
        app.buttons["dateSheet.day.3"].tap()
        app.buttons["handoff.date.cancel"].tap()
        XCTAssertTrue(checkOut.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(checkOut.value as? String, originalEnd, "Cancel keeps the original departure")
        XCTAssertEqual(nights.value as? String, "3")
        let send = app.buttons["handoff.send"]
        XCTAssertTrue(send.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        snapshot("handoff-stay")
        let extras = app.buttons["handoff.extras"]
        reveal(extras, in: app)
        let instructions = app.descendants(matching: .any)["handoff.instructions"]
        XCTAssertFalse(instructions.exists)
        extras.tap()
        XCTAssertTrue(instructions.waitForExistence(timeout: 10))
        let preference = app.buttons["Free cancellation"]
        reveal(preference, in: app)
        let chipWidth = preference.frame.width
        preference.tap()
        XCTAssertTrue(preference.isSelected)
        XCTAssertEqual(preference.frame.width, chipWidth, accuracy: 1, "Picking a preference should not reflow its neighbors")
        snapshot("handoff-preferences")
        app.buttons["handoff.close"].tap()
        let suggestion = app.buttons["detail.suggestion"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10))
        suggestion.tap()
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        XCTAssertTrue(send.isEnabled)
        XCTAssertTrue(guests.isSelected)
        XCTAssertEqual(nights.value as? String, "3")
        XCTAssertFalse(extras.exists)
        XCTAssertTrue(instructions.exists)
        reveal(preference, in: app)
        XCTAssertTrue(preference.isSelected)
        send.tap()
        let status = app.buttons["detail.handoffStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        status.tap()
        XCTAssertTrue(app.buttons["handoff.apply"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testComparisonHasReadableFieldsAndEditableNote() {
        let app = openTask("comparison")
        app.buttons["detail.handoff"].tap()
        app.buttons["handoff.research"].tap()
        app.buttons["handoff.send"].tap()
        let status = app.buttons["detail.handoffStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        status.tap()
        let option = app.descendants(matching: .any)["handoff.optionSource.0"]
        XCTAssertTrue(option.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["Quay House"].exists)
        snapshot("handoff-comparison")
        app.buttons["handoff.edit"].tap()
        let note = app.descendants(matching: .any)["handoff.editNote"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        let text = note.value as? String ?? ""
        XCTAssertTrue(text.contains("Total — NZ$690"))
        XCTAssertFalse(text.contains("| ---"))
    }

    @MainActor
    func testStartFromHandoffsAndKeepDraftWhileChoosingAgain() {
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistOpenRoute": "today", "OpenlistReviewHandoff": "connected",
        ])
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        let open = app.buttons["today.handoffs"]
        XCTAssertTrue(open.waitForExistence(timeout: 12))
        open.tap()
        app.waitForScreen("screen.handoffs", timeout: 12)
        let start = app.buttons["handoffs.new"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        snapshot("handoff-empty")
        start.tap()
        let search = app.textFields["handoffs.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("ryokan")
        let task = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Book the ryokan'")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 10))
        task.tap()
        app.buttons["handoff.checklist"].tap()
        app.buttons["handoff.changeAction"].tap()
        app.buttons["handoff.checklist"].tap()
        app.buttons["handoff.send"].tap()
        let item = app.buttons["handoffs.item"]
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
        let include = app.buttons["handoff.include.1"]
        XCTAssertTrue(include.waitForExistence(timeout: 12))
        include.tap()
        app.buttons["handoff.more"].tap()
        app.buttons["handoff.newRequest"].tap()
        let suggest = app.buttons["handoff.suggest"]
        XCTAssertTrue(suggest.waitForExistence(timeout: 10))
        suggest.tap()
        XCTAssertTrue(app.buttons["Two of us"].waitForExistence(timeout: 10))
        app.buttons["handoff.close"].tap()
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        snapshot("handoff-inbox")
        item.tap()
        let apply = app.buttons["handoff.apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 10))
        XCTAssertEqual(apply.label, "Add 3 steps")
        apply.tap()
        let history = app.buttons["handoffs.history"]
        let receipt = app.buttons["handoffs.receipt"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        XCTAssertFalse(receipt.exists)
        history.tap()
        XCTAssertTrue(receipt.waitForExistence(timeout: 10))
        XCTAssertTrue(receipt.label.contains("Added 3 steps"))
        history.tap()
        XCTAssertTrue(receipt.waitForNonExistence(timeout: 10))
    }

    @MainActor
    func testReviewAndUndoChecklist() {
        let app = openTask()
        let launch = app.buttons["detail.handoff"]
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        snapshot("handoff-task")
        launch.tap()
        let send = app.buttons["handoff.send"]
        let choose = app.buttons["handoff.checklist"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        XCTAssertFalse(send.exists)
        XCTAssertFalse(app.switches["handoff.note"].exists)
        let close = app.buttons["handoff.close"]
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 5))
        // Both the task and the choice should fit on an ordinary phone.
        XCTAssertGreaterThan(close.frame.minY, app.frame.height * 0.18, "Short choices leave the task in view")
        snapshot("handoff-outcomes")
        choose.tap()
        XCTAssertTrue(send.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        XCTAssertEqual(app.switches["handoff.note"].value as? String, "0")
        XCTAssertFalse(app.descendants(matching: .any)["handoff.sharedNote"].exists)
        XCTAssertGreaterThan(close.frame.minY, app.frame.height * 0.12, "A short request fits over its task")
        XCTAssertTrue(send.isHittable)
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
        XCTAssertTrue(status.waitForExistence(timeout: 10), "Undo should return the same result for review")
        status.tap()
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertEqual(save.label, "Add 3 steps", "Keep the previously excluded item unchecked")
    }

    @MainActor
    func testResearchSourcesAndUndo() throws {
        let app = openTask()
        let note = app.descendants(matching: .any)["detail.note"]
        let originalNote = try XCTUnwrap(note.value as? String)
        let status = app.buttons["detail.handoffStatus"]
        app.buttons["detail.handoff"].tap()
        app.buttons["handoff.research"].tap()
        app.switches["handoff.note"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["handoff.sharedNote"].waitForExistence(timeout: 5))
        snapshot("handoff-research")
        app.buttons["handoff.send"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        status.tap()
        let source = app.descendants(matching: .any)["handoff.source.0"]
        XCTAssertTrue(source.waitForExistence(timeout: 12))
        let citation = source.label
        XCTAssertFalse(citation.isEmpty)
        snapshot("handoff-sources")
        app.buttons["handoff.apply"].tap()
        let undo = app.buttons["tray.action"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        XCTAssertTrue((note.value as? String)?.contains("www.japan.travel/") == true)
        undo.tap()
        XCTAssertTrue(status.waitForExistence(timeout: 10), "Undo should return research to review")
        XCTAssertEqual(note.value as? String, originalNote)
        XCTAssertFalse(app.buttons["detail.handoff"].exists)
        status.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        XCTAssertEqual(source.label, citation)
        XCTAssertTrue(app.buttons["handoff.apply"].isEnabled)
    }

    @MainActor
    func testCancelHandOffAndDefaultOff() {
        let app = openTask("off")
        XCTAssertFalse(app.buttons["detail.handoff"].exists)
        let active = openTask("slow")
        active.buttons["detail.handoff"].tap()
        active.buttons["handoff.checklist"].tap()
        active.buttons["handoff.send"].tap()
        let progress = active.buttons["detail.handoffStatus"]
        XCTAssertTrue(active.buttons["handoff.send"].waitForNonExistence(timeout: 12))
        XCTAssertTrue(progress.wait(for: \.isHittable, toEqual: true, timeout: 10))
        progress.tap()
        let stop = active.buttons["handoff.stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        let details = active.buttons["handoff.details"]
        XCTAssertTrue(details.exists)
        XCTAssertTrue(active.staticTexts["handoff.working"].exists)
        XCTAssertEqual(details.value as? String, "Collapsed")
        snapshot("handoff-running")
        details.tap()
        XCTAssertEqual(details.value as? String, "Expanded")
        XCTAssertTrue(stop.isHittable)
        details.tap()
        XCTAssertEqual(details.value as? String, "Collapsed")
        active.buttons["handoff.close"].tap()
        XCTAssertTrue(progress.waitForExistence(timeout: 5), "Closing leaves work active")
        progress.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        stop.tap()
        XCTAssertTrue(active.buttons["detail.handoff"].waitForExistence(timeout: 10))
        XCTAssertFalse(active.buttons["detail.handoffStatus"].exists)
    }

    @MainActor
    func testLargeTextAndPlanLimit() {
        let app = openTask("limit", largeText: true)
        let launch = app.pageBarButton("detail.handoff")
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        XCTAssertEqual(launch.label, "Hand off")
        XCTAssertGreaterThanOrEqual(launch.frame.height, 44)
        XCTAssertLessThanOrEqual(launch.frame.maxX, app.frame.maxX)
        launch.tap()
        reveal(app.buttons["handoff.checklist"], in: app)
        app.buttons["handoff.checklist"].tap()
        let send = app.buttons["handoff.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        reveal(send, in: app)
        XCTAssertLessThanOrEqual(send.frame.maxX, app.frame.maxX)
        XCTAssertGreaterThanOrEqual(send.frame.minX, app.frame.minX)
        if send.frame.maxY > app.frame.maxY - 30 { app.swipeUp() }
        XCTAssertTrue(send.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertLessThanOrEqual(send.frame.maxY, app.frame.maxY)
        snapshot("handoff-large")
        send.tap()
        let status = app.buttons["detail.handoffStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        reveal(status, in: app)
        status.tap()
        let error = app.staticTexts["handoff.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 12))
        XCTAssertTrue(error.label.contains("usage limit"))
        XCTAssertTrue(app.descendants(matching: .any)["handoff.manageUsage"].exists)
        XCTAssertFalse(app.buttons["handoff.apply"].exists)
        XCTAssertFalse(app.buttons["tray.action"].exists)
    }
}
