import XCTest

/// A list's Icon & colour, from its page: the ring (the list's icon, in
/// its colour) and the menu open it; a colour and one of the ten symbols
/// show at once, the symbol in the ring's place, and the list keeps them.
/// Picking the symbol on show again goes back to the ring. No emoji are
/// offered (DESIGN.md, "List icons").
final class ListAppearanceUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testTheTileChangesTheListsIconAndColour() {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "list:Weekend in Kyoto"])
        app.launch()
        app.waitForScreen("screen.list", timeout: 30)
        let tile = app.buttons["list.icon"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, "Violet", "The ring wears the list's colour")
        tile.tap()

        let bolt = app.buttons["appearance.symbol.bolt"]
        XCTAssertTrue(bolt.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'appearance.symbol.'")).count, 10,
                       "The ten symbols")
        XCTAssertFalse(app.textFields.firstMatch.exists, "No emoji field")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'appearance.symbol.' AND selected == true")).count, 0,
                       "An emoji list wears the ring: no symbol is picked")
        snapshot(app, "list-appearance-sheet")
        bolt.tap()
        XCTAssertTrue(bolt.isSelected)
        let cover = app.descendants(matching: .any)["appearance.cover"]
        XCTAssertEqual(cover.label, "Weekend in Kyoto, Violet, Bolt", "The cover shows the symbol at once")

        let teal = app.buttons["appearance.colour.teal"]
        reveal(teal, in: app)
        teal.tap()
        XCTAssertTrue(teal.isSelected)
        XCTAssertFalse(app.buttons["appearance.colour.violet"].isSelected)
        snapshot(app, "list-appearance-symbol")
        closeSheet(app)
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, "Teal, Bolt")

        app.launch()
        app.waitForScreen("screen.list", timeout: 30)
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, "Teal, Bolt", "The list keeps its colour and symbol")
        app.buttons["list.options"].tap()
        // The menu's item, which shares its name with the tile.
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Icon & colour", "list.icon")).firstMatch.tap()
        XCTAssertTrue(bolt.waitForExistence(timeout: 5))
        XCTAssertTrue(bolt.isSelected)
        bolt.tap()
        XCTAssertFalse(bolt.isSelected, "The symbol on show again goes back to the ring")
        reveal(teal, in: app)
        XCTAssertTrue(teal.isSelected, "The list keeps its colour")
        closeSheet(app)
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, "Teal")
    }

    /// Puts the sheet away as a person does: a swipe down from its grabber
    /// (PhoneListStyle has no Done).
    @MainActor
    private func closeSheet(_ app: XCUIApplication) {
        let sheet = app.descendants(matching: .any)["sheet.appearance"]
        let top = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01))
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 600)))
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "The sheet goes")
    }

    /// Scrolls the sheet until `element` is on screen.
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let scroll = app.scrollViews["appearance.scroll"]
        for _ in 0..<4 where !(element.exists && element.isHittable) {
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -160)))
        }
        XCTAssertTrue(element.isHittable)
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
