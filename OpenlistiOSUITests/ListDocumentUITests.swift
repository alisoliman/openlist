import XCTest

/// Uses the real review fixture's existing subtree. Disclosure changes are
/// saved, and the same task still supports its shared gestures and detail.
final class ListDocumentUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testSubtaskDisclosurePersistsAndSharedSwipeStillWorks() {
        let app = launch()
        let disclosure = app.buttons["Subtasks of Book the ryokan"]
        reveal(disclosure, in: app)
        XCTAssertEqual(disclosure.value as? String, "Expanded, 1 of 3 done")
        disclosure.tap()
        XCTAssertEqual(disclosure.value as? String, "Collapsed, 1 of 3 done")
        let child = app.buttons["Email Kasuga about the tatami room"]
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: child)
        XCTAssertEqual(XCTWaiter().wait(for: [hidden], timeout: 5), .completed)
        XCTAssertTrue(app.staticTexts["7 open · 2 of 9 done"].exists, "Folding changes visibility, not the document's open count")

        app.launch()
        app.waitForScreen("screen.list", timeout: 30)
        reveal(disclosure, in: app)
        XCTAssertEqual(disclosure.value as? String, "Collapsed, 1 of 3 done", "Stored collapse survives relaunch")
        disclosure.tap()
        XCTAssertTrue(child.waitForExistence(timeout: 5))
        XCTAssertEqual(disclosure.value as? String, "Expanded, 1 of 3 done")

        // The swipe right a parent shares with every row: its date sheet.
        let task = app.descendants(matching: .any).matching(identifier: "task.swipe.Book the ryokan").firstMatch
        let start = task.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: task.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        // It's planned for tomorrow already; today moves it.
        XCTAssertTrue(app.buttons["dateSheet.today"].waitForExistence(timeout: 5))
        app.buttons["dateSheet.today"].tap()
        XCTAssertTrue(app.staticTexts["Moved to Today"].waitForExistence(timeout: 5))
        app.buttons["tray.action"].tap()
        XCTAssertEqual(disclosure.value as? String, "Expanded, 1 of 3 done")

        app.buttons["Book the ryokan"].tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertEqual(app.textFields["detail.title"].value as? String, "Book the ryokan")
        XCTAssertEqual(app.descendants(matching: .any)["detail.steps"].label, "Steps, 1 of 3 done")
    }

    @MainActor
    func testBulkSelectionUsesVisibleOpenTasksAfterDisclosure() {
        let app = launch()
        let disclosure = app.buttons["Subtasks of Book the ryokan"]
        reveal(disclosure, in: app)
        disclosure.tap()
        app.pickFromMenu("list.options", "Select tasks")
        XCTAssertTrue(app.staticTexts["0 selected"].waitForExistence(timeout: 5), "The page itself selects")
        XCTAssertFalse(app.buttons["Email Kasuga about the tatami room"].exists, "A folded subtask isn't there to pick")
        let parent = app.buttons["Book the ryokan"]
        for _ in 0..<6 where !parent.isHittable { app.swipeUp() }
        parent.tap()
        XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
        app.buttons["select.done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["select.count"].waitForNonExistence(timeout: 5))
        reveal(disclosure, in: app)
        disclosure.tap()
        app.pickFromMenu("list.options", "Select tasks")
        let child = app.buttons["Email Kasuga about the tatami room"]
        for _ in 0..<6 where !child.isHittable { app.swipeUp() }
        child.tap()
        XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5), "Shown, a subtask is picked like any task")
        XCTAssertFalse(app.screen("screen.taskDetail").exists)
    }

    @MainActor
    func testReturnAddsTasksToTheSameSection() {
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistDocumentFixture": "1",
            "OpenlistOpenRoute": "list:Document review",
        ])
        app.launch()
        app.waitForScreen("screen.list", timeout: 30)

        let heading = app.buttons["Before we go"]
        let addTask = app.buttons["Add task under Before we go"]
        reveal(addTask, in: app)
        addTask.tap()

        let field = app.textFields["list.inlineTaskField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.type("Check airport transfers\n", into: field)
        app.type("Print the itinerary\n", into: field)
        XCTAssertTrue(field.exists, "Return keeps the entry field available")
        snapshot(app, "list-inline-entry")

        app.launch()
        app.waitForScreen("screen.list", timeout: 30)

        let firstTask = app.buttons["Check airport transfers"]
        let secondTask = app.buttons["Print the itinerary"]
        reveal(firstTask, in: app)
        reveal(secondTask, in: app)
        XCTAssertLessThan(firstTask.frame.minY, secondTask.frame.minY)

        reveal(heading, in: app)
        heading.tap()
        XCTAssertEqual(heading.value as? String, "Collapsed")
        XCTAssertFalse(firstTask.exists)
        XCTAssertFalse(secondTask.exists)
        XCTAssertTrue(addTask.waitForNonExistence(timeout: 5))
        reveal(app.buttons["Pick up the rail passes"], in: app)
    }

    @MainActor
    func testDocumentSectionsAndTaskFoldsInLightAppearance() {
        checkDocument(appearance: "light")
    }

    @MainActor
    func testDocumentSectionsAndTaskFoldsInDarkAppearanceWithReduceMotion() {
        checkDocument(appearance: "dark")
    }

    @MainActor
    func testDocumentSectionsAndTaskFoldsAtAccessibilityXXXL() {
        checkDocument(appearance: "light", largeType: true)
    }

    @MainActor
    private func checkDocument(appearance: String, largeType: Bool = false) {
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistDocumentFixture": "1",
            "OpenlistOpenRoute": "list:Document review",
        ])
        app.launchArguments += ["-settings.appearance", appearance]
        if appearance == "dark" {
            // The existing preference feeds PhoneRootView's OLStyle, whose
            // animation helper is also used by both document disclosures.
            app.launchArguments += ["-settings.reducesMotion", "YES"]
        }
        if largeType {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        app.waitForScreen("screen.list", timeout: 30)
        let prefix = "list-document-\(largeType ? "xxxl" : appearance)"
        let heading = app.buttons["Before we go"]
        let branch = app.buttons["Subtasks of Renew passports"]
        let firstNote = app.staticTexts["Bring the travel folder."]
        let nextHeading = app.buttons["In Kyoto"]
        let nextNoteText = "Ryokan check-in is at 15:00. Leave the bags at reception if we arrive early."
        let nextNote = app.staticTexts[nextNoteText]
        reveal(heading, in: app)
        XCTAssertEqual(heading.value as? String, "Expanded")
        XCTAssertEqual(branch.value as? String, "Collapsed, 1 of 2 done")
        if largeType {
            XCTAssertGreaterThan(heading.frame.height, 65, "The document must actually render at accessibility XXXL")
        }
        snapshot(app, "\(prefix)-expanded")
        reveal(firstNote, in: app)
        snapshot(app, "\(prefix)-first-note")
        reveal(heading, in: app)
        heading.tap()
        XCTAssertEqual(heading.value as? String, "Collapsed")
        XCTAssertFalse(branch.exists, "The parent task belongs to the folded heading's section")
        XCTAssertFalse(firstNote.exists, "The paragraph belongs to the folded heading's section")
        reveal(nextHeading, in: app)
        XCTAssertEqual(nextHeading.value as? String, "Expanded")
        reveal(nextNote, in: app)
        snapshot(app, "\(prefix)-section-collapsed")

        app.launch()
        app.waitForScreen("screen.list", timeout: 30)
        reveal(heading, in: app)
        XCTAssertEqual(heading.value as? String, "Collapsed", "The heading fold is stored across relaunch")
        heading.tap()
        reveal(branch, in: app)
        XCTAssertEqual(branch.value as? String, "Collapsed, 1 of 2 done", "Opening a section preserves its task's own fold")
        branch.tap()
        XCTAssertEqual(branch.value as? String, "Expanded, 1 of 2 done")
        let child = app.buttons["Submit the passport applications"]
        reveal(child, in: app)
        XCTAssertTrue(app.buttons["Get passport photos"].exists)
        snapshot(app, "\(prefix)-subtasks-expanded")

        app.pickFromMenu("list.options", "Select tasks")
        XCTAssertTrue(app.staticTexts["0 selected"].waitForExistence(timeout: 5))
        // Only tasks select: a note or a heading tapped stays as it is.
        let prose = app.staticTexts["Bring the travel folder."]
        if prose.exists, prose.isHittable { prose.tap() }
        XCTAssertTrue(app.staticTexts["0 selected"].exists, "Bulk selection must contain open tasks only")
        snapshot(app, "\(prefix)-tasks-only-selection")
        app.buttons["select.done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["select.count"].waitForNonExistence(timeout: 5))

        app.launchEnvironment["OpenlistOpenRoute"] = "list:Travel notes"
        app.launch()
        app.waitForScreen("screen.list", timeout: 30)
        let note = app.staticTexts["Keep the train confirmation here."]
        reveal(note, in: app)
        XCTAssertFalse(app.staticTexts["Nothing here yet"].exists, "Prose is document content even without tasks")
        app.buttons["list.options"].tap()
        XCTAssertTrue(app.buttons["Select tasks"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Select tasks"].isEnabled)
        app.dismissMenu()
        snapshot(app, "\(prefix)-paragraph-only")
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "list:Weekend in Kyoto"])
        app.launch()
        app.waitForScreen("screen.list", timeout: 30)
        return app
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let top = app.statusBars.firstMatch.exists ? app.statusBars.firstMatch.frame.maxY : app.frame.minY
        let bottom = app.dock("capture").frame.minY
        for _ in 0..<12 {
            if element.exists, element.isHittable, element.frame.minY >= top, element.frame.maxY <= bottom { break }
            guard element.exists, !element.frame.isEmpty else {
                app.swipeUp()
                continue
            }
            let distance = element.frame.minY < top
                ? min(280, max(80, top - element.frame.minY + 16))
                : -min(280, max(80, element.frame.maxY - bottom + 16))
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)))
        }
        XCTAssertTrue(element.exists)
        XCTAssertTrue(element.isHittable)
        XCTAssertTrue(app.frame.contains(element.frame))
        XCTAssertLessThanOrEqual(element.frame.maxY, app.dock("capture").frame.minY)
    }

    @MainActor
    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["OPENLIST_SHOTS_DIR"], !folder.isEmpty {
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: url)
        }
    }
}
