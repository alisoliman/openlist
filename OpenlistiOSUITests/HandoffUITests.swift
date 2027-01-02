import XCTest

/// Sample libraries opt into a local agent. No interactive sign-in, paid
/// calls or host credentials are necessary on a developer Mac or on CI.
final class HandoffUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func openTask(_ mode: String = "connected", largeText: Bool = false) -> XCUIApplication {
        let task = mode == "comparison" ? "Find hotels in Auckland" : "Book the ryokan"
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistOpenRoute": "task:\(task)", "OpenlistReviewHandoff": mode,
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
    private func choose(_ id: String, in app: XCUIApplication) {
        let menu = app.buttons["handoff.actions"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        if !menu.isHittable { reveal(menu, in: app) }
        menu.tap()
        let action = app.buttons["handoff.\(id)"]
        XCTAssertTrue(action.wait(for: \.isHittable, toEqual: true, timeout: 5))
        action.tap()
    }

    @MainActor
    func testCanStartInTaskWithoutSharingOrOpeningSettings() {
        let app = openTask("off")
        XCTAssertFalse(app.buttons["detail.handoff"].exists)
        let more = app.buttons["detail.more"]
        more.tap()
        let connect = app.buttons["Ask ChatGPT…"]
        XCTAssertTrue(connect.waitForExistence(timeout: 5))
        connect.tap()
        let signIn = app.buttons["chatgpt.continue"]
        XCTAssertTrue(signIn.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertFalse(app.buttons["handoff.suggest"].exists)
        snapshot("handoff-task-signin")
        signIn.tap()
        let welcome = app.buttons["Got it"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 8))
        welcome.tap()
        XCTAssertTrue(app.buttons["handoff.suggest"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["handoff.send"].exists)
        XCTAssertFalse(app.switches["settings.handoffSuggestions"].exists)
        app.buttons["handoff.close"].tap()
        XCTAssertTrue(app.buttons["detail.handoff"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["detail.suggestion"].exists)
        XCTAssertFalse(app.buttons["detail.handoffStatus"].exists)
    }

    @MainActor
    func testRequestTravelsWithThePlanWithoutSharingTheNote() {
        let app = openTask()
        app.buttons["detail.handoff"].tap()
        let request = app.descendants(matching: .any)["handoff.request"]
        XCTAssertTrue(request.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertFalse(app.buttons["handoff.research"].exists)
        let plan = app.buttons["handoff.suggest"]
        XCTAssertEqual(plan.label, "Suggest")
        request.tap()
        let direction = "Compare hotels near a station"
        request.typeText(direction)
        XCTAssertEqual(plan.label, "Plan with ChatGPT")
        app.buttons["handoff.doneTyping"].tap()
        plan.tap()
        let instructions = app.descendants(matching: .any)["handoff.instructions"]
        XCTAssertTrue(instructions.waitForExistence(timeout: 10))
        XCTAssertEqual(instructions.value as? String, direction)
        XCTAssertEqual(app.switches["handoff.note"].value as? String, "0")
        XCTAssertFalse(app.buttons["handoff.send"].isEnabled)
    }

    @MainActor
    func testConnectAndTurnOffInSettings() {
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistOpenRoute": "settings", "OpenlistReviewHandoff": "off",
        ])
        app.launch()
        app.waitForScreen("screen.settings", timeout: 45)
        let signIn = app.buttons["chatgpt.continue"]
        reveal(signIn, in: app)
        XCTAssertFalse(app.switches["settings.chatgpt"].exists, "Getting started needs only one explicit sign-in action")
        XCTAssertFalse(app.switches["settings.handoffSuggestions"].exists)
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
        if !account.isHittable { app.swipeDown() }
        account.tap()
        let turnOff = app.buttons["chatgpt.disable"]
        XCTAssertTrue(turnOff.waitForExistence(timeout: 5))
        turnOff.tap()
        let disconnect = app.buttons["Turn off and sign out"]
        XCTAssertTrue(disconnect.waitForExistence(timeout: 10))
        disconnect.tap()
        XCTAssertTrue(account.waitForNonExistence(timeout: 10))
        XCTAssertTrue(signIn.waitForExistence(timeout: 10))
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
        let app = openTask("comparison")
        app.buttons["detail.handoff"].tap()
        let suggest = app.buttons["handoff.suggest"]
        XCTAssertTrue(suggest.waitForExistence(timeout: 10))
        suggest.tap()
        let guests = app.buttons["handoff.fact.0.guests"]
        XCTAssertTrue(guests.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["handoff.send"].isEnabled)
        XCTAssertTrue(app.staticTexts["handoff.searchNotice"].exists)
        XCTAssertFalse(app.buttons["Two of us"].exists, "No form until you choose a detail")
        guests.tap()
        let pair = app.buttons["Two of us"]
        XCTAssertTrue(pair.waitForExistence(timeout: 5))
        pair.tap()
        XCTAssertTrue(pair.waitForNonExistence(timeout: 5))
        XCTAssertTrue((guests.value as? String)?.contains("2 adults") == true)
        guests.tap()
        XCTAssertTrue(pair.waitForExistence(timeout: 5))
        XCTAssertTrue(pair.isSelected)
        app.buttons["Family"].tap()
        let cancel = app.buttons["handoff.fact.cancel"]
        XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 5))
        cancel.tap()
        XCTAssertTrue(pair.waitForNonExistence(timeout: 5))
        XCTAssertTrue((guests.value as? String)?.contains("2 adults") == true)
        XCTAssertFalse(app.descendants(matching: .any)["handoff.nextQuestion"].exists)
        XCTAssertTrue(app.buttons["handoff.options"].exists)
        snapshot("handoff-essentials")
        XCTAssertFalse(app.buttons["handoff.send"].isEnabled)
        let dates = app.buttons["handoff.fact.1.stay"]
        dates.tap()
        let done = app.buttons["handoff.fact.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertFalse(done.isEnabled)
        XCTAssertFalse(app.buttons["dateSheet.previous"].isEnabled, "A stay can't start last month")
        let tomorrow = app.buttons["dateSheet.day.1"]
        if !tomorrow.exists { app.buttons["dateSheet.next"].tap() }
        XCTAssertTrue(tomorrow.wait(for: \.isHittable, toEqual: true, timeout: 5))
        tomorrow.tap()
        XCTAssertTrue(tomorrow.isSelected)
        XCTAssertFalse(done.isEnabled, "An arrival alone is not a stay")
        snapshot("handoff-check-in")
        let end = app.buttons["dateSheet.day.4"]
        if !end.exists { app.buttons["dateSheet.next"].tap() }
        XCTAssertTrue(end.wait(for: \.isHittable, toEqual: true, timeout: 5))
        end.tap()
        let nights = app.descendants(matching: .any)["handoff.nights"]
        XCTAssertEqual(nights.value as? String, "3")
        XCTAssertTrue(done.isEnabled)
        let middle = app.buttons["dateSheet.day.3"]
        // A departure on the first day of the month may have no preceding days in its grid.
        let previousPage = !middle.exists
        if previousPage { app.buttons["dateSheet.previous"].tap() }
        XCTAssertTrue(middle.wait(for: \.isSelected, toEqual: true, timeout: 5), "The stay includes its middle days")
        if previousPage { app.buttons["dateSheet.next"].tap() }
        XCTAssertTrue(end.wait(for: \.isSelected, toEqual: true, timeout: 5))
        snapshot("handoff-range")
        done.tap()
        XCTAssertTrue(dates.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let original = dates.value as? String
        XCTAssertTrue(original?.contains("3 nights") == true)
        dates.tap()
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        XCTAssertTrue(end.isSelected)
        end.tap()
        XCTAssertFalse(done.isEnabled, "Starting over clears the old departure")
        cancel.tap()
        XCTAssertTrue(dates.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(dates.value as? String, original, "Cancel keeps the original departure")
        let send = app.buttons["handoff.send"]
        XCTAssertTrue(send.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        snapshot("handoff-stay")
        let extras = app.buttons["handoff.extras"]
        reveal(extras, in: app)
        let instructions = app.descendants(matching: .any)["handoff.instructions"]
        XCTAssertFalse(instructions.exists)
        extras.tap()
        XCTAssertTrue(instructions.waitForExistence(timeout: 10))
        let priorities = app.buttons["handoff.fact.3.multiple"]
        reveal(priorities, in: app)
        priorities.tap()
        let preference = app.buttons["Free cancellation"]
        XCTAssertTrue(preference.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let chipWidth = preference.frame.width
        preference.tap()
        XCTAssertTrue(preference.isSelected)
        XCTAssertEqual(preference.frame.width, chipWidth, accuracy: 1, "Picking a preference should not reflow its neighbors")
        snapshot("handoff-preferences")
        done.tap()
        XCTAssertTrue(preference.waitForNonExistence(timeout: 5))
        app.buttons["handoff.close"].tap()
        let suggestion = app.buttons["detail.suggestion"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10))
        suggestion.tap()
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        XCTAssertTrue(send.isEnabled)
        XCTAssertTrue((guests.value as? String)?.contains("2 adults") == true)
        XCTAssertEqual(dates.value as? String, original)
        XCTAssertTrue((priorities.value as? String)?.contains("Free cancellation") == true)
        priorities.tap()
        XCTAssertTrue(preference.waitForExistence(timeout: 5))
        XCTAssertTrue(preference.isSelected)
        cancel.tap()
        XCTAssertTrue(send.wait(for: \.isHittable, toEqual: true, timeout: 5))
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
        choose("research", in: app)
        app.buttons["handoff.send"].tap()
        let status = app.buttons["detail.handoffStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        status.tap()
        let option = app.descendants(matching: .any)["handoff.optionSource.0"]
        XCTAssertTrue(option.waitForExistence(timeout: 12))
        for (id, name, price) in [(0, "Quay House", "NZ$690"), (1, "Kauri Court", "NZ$585"), (2, "Little Harbour", "NZ$750")] {
            let detail = app.buttons["handoff.optionDetails.\(id)"]
            XCTAssertTrue(detail.wait(for: \.isHittable, toEqual: true, timeout: 5), "Compare every price without scrolling")
            XCTAssertEqual(detail.label, name)
            XCTAssertTrue((detail.value as? String)?.contains(price) == true)
            XCTAssertTrue(app.buttons["handoff.keep.\(id)"].isHittable)
        }
        snapshot("handoff-comparison")
        app.buttons["handoff.optionDetails.1"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["handoff.optionSource.1"].waitForExistence(timeout: 5))
        XCTAssertTrue(option.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Near the gardens"].exists)
        XCTAssertEqual(app.buttons["handoff.apply"].label, "Save all to note", "Looking at the terms never changes the shortlist")
        let bookmark = app.buttons["handoff.keep.0"]
        bookmark.tap()
        XCTAssertTrue(bookmark.isSelected)
        XCTAssertEqual(app.buttons["handoff.apply"].label, "Save 1 to note")
        XCTAssertFalse(app.buttons["handoff.edit"].exists)
        app.buttons["handoff.clearSelection"].tap()
        XCTAssertFalse(bookmark.isSelected)
        app.buttons["handoff.edit"].tap()
        let note = app.descendants(matching: .any)["handoff.editNote"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        let text = note.value as? String ?? ""
        XCTAssertTrue(text.contains("Total — NZ$690"))
        XCTAssertFalse(text.contains("| ---"))
    }

    @MainActor
    func testRefineShortlistAndRestoreInReview() {
        let app = openTask("comparison")
        app.buttons["detail.handoff"].tap()
        choose("research", in: app)
        app.buttons["handoff.send"].tap()
        let status = app.buttons["detail.handoffStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        status.tap()
        let keep = app.buttons["handoff.keep.0"]
        XCTAssertTrue(keep.wait(for: \.isHittable, toEqual: true, timeout: 12))
        keep.tap()
        let field = app.textFields["handoff.refinement"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Cheapest")
        let change = app.buttons["handoff.refine"]
        XCTAssertTrue(change.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        change.tap()
        let revised = app.staticTexts["Lowest sample price · 3 nights"]
        XCTAssertTrue(revised.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["Quay House"].exists, "Only the selected draft is considered")
        XCTAssertFalse(app.staticTexts["Kauri Court"].exists)
        XCTAssertTrue(keep.isSelected, "A revised stay keeps its bookmark")
        XCTAssertEqual(app.buttons["handoff.apply"].label, "Save 1 to note")
        snapshot("handoff-refinement")
        app.buttons["handoff.more"].tap()
        app.buttons["handoff.restoreDraft"].tap()
        XCTAssertTrue(revised.waitForNonExistence(timeout: 5))
        XCTAssertTrue(keep.isSelected)
        XCTAssertEqual(app.buttons["handoff.apply"].label, "Save 1 to note")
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
        choose("checklist", in: app)
        app.buttons["handoff.changeAction"].tap()
        choose("checklist", in: app)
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
        XCTAssertTrue(app.buttons["handoff.fact.0.guests"].waitForExistence(timeout: 10))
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
        let request = app.descendants(matching: .any)["handoff.request"]
        XCTAssertTrue(request.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["handoff.actions"].isHittable)
        XCTAssertFalse(send.exists)
        XCTAssertFalse(app.switches["handoff.note"].exists)
        let close = app.buttons["handoff.close"]
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 5))
        // Both the task and the choice should fit on an ordinary phone.
        XCTAssertGreaterThan(close.frame.minY, app.frame.height * 0.18, "Short choices leave the task in view")
        snapshot("handoff-outcomes")
        choose("checklist", in: app)
        XCTAssertTrue(send.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        XCTAssertEqual(app.switches["handoff.note"].value as? String, "0")
        XCTAssertFalse(app.descendants(matching: .any)["handoff.sharedNote"].exists)
        XCTAssertGreaterThan(close.frame.minY, app.frame.height * 0.12, "A short request fits over its task")
        XCTAssertTrue(send.isHittable)
        snapshot("handoff-compose")
        let preview = app.buttons["handoff.payload"]
        preview.tap()
        let done = app.buttons["handoff.payloadDone"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["handoff.payloadTitle"].label, "Book the ryokan")
        let note = app.staticTexts["handoff.payloadNote"]
        XCTAssertFalse(note.exists)
        done.tap()
        let toggle = app.switches["handoff.note"]
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        preview.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.label, "Ask for a room with a garden view. They hold it for a week.")
        done.tap()
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "0")
        preview.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertFalse(note.exists, "Turning note sharing back off changes the outgoing request")
        done.tap()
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
        let inline = app.buttons["detail.addSteps"]
        XCTAssertTrue(inline.waitForExistence(timeout: 10))
        XCTAssertEqual(inline.label, "Add 3 steps")
        let item = app.buttons["detail.include.0"]
        XCTAssertEqual(app.buttons["detail.include.1"].value as? String, "Excluded")
        item.tap()
        XCTAssertEqual(inline.label, "Add 2 steps")
        snapshot("handoff-inline-steps")
        reveal(inline, in: app)
        inline.tap()
        XCTAssertTrue(launch.waitForExistence(timeout: 10))
        XCTAssertEqual(steps.label, "Steps, 1 of 5 done")
        app.buttons["tray.action"].tap()
        XCTAssertTrue(inline.waitForExistence(timeout: 10))
        XCTAssertEqual(steps.label, "Steps, 1 of 3 done")
        XCTAssertEqual(inline.label, "Add 2 steps", "Undo preserves the inline selection")
        item.tap()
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
        choose("research", in: app)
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
        choose("checklist", in: active)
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
        XCTAssertEqual(launch.label, "Ask for help")
        XCTAssertGreaterThanOrEqual(launch.frame.height, 44)
        XCTAssertLessThanOrEqual(launch.frame.maxX, app.frame.maxX)
        launch.tap()
        choose("checklist", in: app)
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
