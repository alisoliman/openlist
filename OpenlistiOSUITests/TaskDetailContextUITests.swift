import UIKit
import XCTest

final class TaskDetailContextUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testExpandNestedStepsWithoutLeavingTheTask() {
        let root = "Send Jun the photos from Nara"
        let child = "Pick the best photos"
        let grandchild = "Edit the portraits"
        let leaf = "Crop the group photo"
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistInboxHierarchyFixture": "1", "OpenlistNestedStepsFixture": "1",
            "OpenlistOpenRoute": "task:\(root)"
        ])
        app.launch()
        app.waitForScreen("screen.taskDetail", timeout: 45)
        waitForTitle(root, in: app)
        let steps = app.descendants(matching: .any)["detail.steps"]
        let branch = steps.buttons["Subtasks of \(child)"]
        reveal(branch, in: app)
        XCTAssertEqual(branch.value as? String, "Collapsed, 1 of 2 done")
        XCTAssertFalse(steps.buttons[grandchild].exists)
        branch.tap()
        let nested = steps.buttons["Subtasks of \(grandchild)"]
        reveal(nested, in: app)
        XCTAssertEqual(nested.value as? String, "Collapsed, 0 of 1 done")
        XCTAssertTrue(steps.buttons["Reopen Review the contact sheet"].exists)
        nested.tap()
        let last = steps.buttons[leaf]
        reveal(last, in: app)
        XCTAssertGreaterThan(last.frame.minX, steps.buttons[grandchild].frame.minX)
        XCTAssertGreaterThan(steps.buttons[grandchild].frame.minX, steps.buttons[child].frame.minX)
        XCTAssertEqual(steps.label, "Steps, 1 of 2 done", "Grandchildren do not inflate the parent count")
        snapshot("detail-expanded")
        reveal(branch, in: app)
        branch.tap()
        XCTAssertTrue(last.waitForNonExistence(timeout: 5))
        branch.tap()
        reveal(last, in: app)
        XCTAssertEqual(steps.buttons.matching(identifier: leaf).count, 1)
        XCTAssertEqual(nested.value as? String, "Expanded, 0 of 1 done")
        last.press(forDuration: 1)
        app.buttons["Move to Trash"].firstMatch.tap()
        XCTAssertTrue(last.waitForNonExistence(timeout: 5))
        XCTAssertFalse(nested.exists)
        XCTAssertTrue(steps.buttons[grandchild].exists)
        app.buttons["tray.action"].tap()
        reveal(last, in: app)
        last.tap()
        waitForTitle(leaf, in: app)
    }

    @MainActor
    func testTrashAndUndoStepsFromTheParentTask() {
        let parent = "Book the ryokan"
        let done = "Compare Gion vs Arashiyama"
        let open = "Pay the ryokan deposit"
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "task:\(parent)"])
        app.launch()
        app.waitForScreen("screen.taskDetail", timeout: 45)
        let steps = app.descendants(matching: .any)["detail.steps"]
        XCTAssertEqual(steps.label, "Steps, 1 of 3 done")

        let completed = steps.buttons[done]
        reveal(completed, in: app)
        let start = completed.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -100, dy: 0)), withVelocity: .slow,
                    thenHoldForDuration: 0.3)
        // SwiftUI doesn't expose the revealed action as a separate XCTest button.
        XCTAssertTrue(completed.exists)
        snapshot("detail-swipe-trash")
        let trailing = steps.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0))
        trailing.withOffset(CGVector(dx: -36, dy: completed.frame.midY - steps.frame.minY)).tap()
        XCTAssertTrue(steps.buttons[done].waitForNonExistence(timeout: 5))
        XCTAssertEqual(steps.label, "Steps, 0 of 2 done")
        XCTAssertTrue(steps.buttons[open].exists)
        app.buttons["tray.action"].tap()
        XCTAssertTrue(steps.buttons[done].waitForExistence(timeout: 5))
        XCTAssertEqual(steps.label, "Steps, 1 of 3 done")

        // Drag across the whole row. A swipe starting at its center only reveals the action.
        let row = steps.buttons[open]
        let right = row.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5))
        let left = row.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        right.press(forDuration: 0.05, thenDragTo: left, withVelocity: .fast, thenHoldForDuration: 0.2)
        XCTAssertTrue(steps.buttons[open].waitForNonExistence(timeout: 5))
        relaunch(app, route: "task:\(parent)", screen: "screen.taskDetail")
        waitForTitle(parent, in: app)
        XCTAssertFalse(steps.buttons[open].exists)
        XCTAssertTrue(steps.buttons[done].exists)
        XCTAssertEqual(steps.label, "Steps, 1 of 2 done")
    }

    @MainActor
    func testPushedTaskScrollsVerticallyAndReturnsWithAnEdgeSwipe() {
        let parent = "Book the ryokan"
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "task:\(parent)"])
        app.launch()
        app.waitForScreen("screen.taskDetail", timeout: 45)
        waitForTitle(parent, in: app)
        let back = app.pageBarButton("Back to Weekend in Kyoto")
        XCTAssertTrue(back.isHittable)
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 200)),
                     withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(back.isHittable)
        waitForTitle(parent, in: app)
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 2, dy: 0))
        edge.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)),
                   withVelocity: XCUIGestureVelocity(rawValue: 1200), thenHoldForDuration: 0)
        let list = app.waitForScreen("screen.list")
        app.waitForScreenToClose("screen.taskDetail")

        // A task opened from its list can also go back from within the page.
        let row = list.buttons[parent].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let detail = app.waitForScreen("screen.taskDetail")
        waitForTitle(parent, in: app)
        let start = detail.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.72))
        start.press(forDuration: 0.05, thenDragTo: detail.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.72)))
        app.waitForScreenToClose("screen.taskDetail")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSwipeRightFromAnOpenStepReturnsToItsParent() {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { if isPad { XCUIDevice.shared.orientation = .portrait } }
        let parent = "Book the ryokan"
        let child = "Pay the ryokan deposit"
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "task:\(parent)"])
        app.launch()
        let detail = app.waitForScreen("screen.taskDetail", timeout: 45)
        let steps = detail.descendants(matching: .any)["detail.steps"]
        steps.buttons[child].tap()
        waitForTitle(child, in: app)
        if isPad {
            XCTAssertTrue(app.screen("screen.list").isHittable, "The parent should return in the task column")
            snapshot("detail-step-column")
        }
        // Start well away from the screen edge so this also exercises the iPad column.
        let start = detail.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.6))
        start.press(forDuration: 0.05, thenDragTo: detail.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.6)))
        waitForTitle(parent, in: app)
        XCTAssertTrue(steps.buttons[child].exists)
    }

    @MainActor
    func testParentContextIsReachableAtLargeTextAndReturnsWithoutNavigationLoops() {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "task:Pay the ryokan deposit"])
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        app.waitForScreen("screen.taskDetail", timeout: 45)
        waitForTitle("Pay the ryokan deposit", in: app)
        XCTAssertGreaterThan(app.textFields["detail.title"].frame.height, 60,
                             "The task title must actually render at accessibility XXXL")
        let parent = app.buttons["detail.parent"]
        reveal(parent, in: app)
        XCTAssertEqual(parent.label, "Step of Book the ryokan, 1 of 3 steps done")
        XCTAssertGreaterThanOrEqual(parent.frame.height, 44)
        XCTAssertGreaterThanOrEqual(parent.frame.minX, app.frame.minX)
        XCTAssertLessThanOrEqual(parent.frame.maxX, app.frame.maxX)
        snapshot("detail-parent-xxxl")
        parent.tap()
        waitForTitle("Book the ryokan", in: app)
        XCTAssertFalse(app.buttons["detail.parent"].exists)

        let child = app.buttons["Pay the ryokan deposit"]
        reveal(child, in: app)
        child.tap()
        waitForTitle("Pay the ryokan deposit", in: app)
        reveal(parent, in: app)
        parent.tap()
        waitForTitle("Book the ryokan", in: app)
        let back = app.pageBarButton("Back to Weekend in Kyoto")
        XCTAssertTrue(back.isHittable)
        back.tap()
        app.waitForScreen("screen.list")
        XCTAssertFalse(app.screen("screen.taskDetail").exists, "Returning to the parent must not leave duplicate child/parent pages behind it")
    }

    @MainActor
    func testArchivedTaskCanClearItsExistingTodaySelectionButCannotEnableItAgain() {
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "task:Start Piranesi"])
        app.launch()
        app.waitForScreen("screen.taskDetail", timeout: 45)
        XCTAssertFalse(app.detailIsPlannedForToday())
        app.buttons["detail.more"].tap()
        app.buttons["Plan for today"].tap()
        XCTAssertTrue(app.detailIsPlannedForToday())

        relaunch(app, route: "lists", screen: "screen.lists")
        app.buttons["Reading"].firstMatch.press(forDuration: 1)
        app.buttons["Archive"].tap()
        XCTAssertTrue(app.staticTexts["Archived “Reading”"].waitForExistence(timeout: 5))
        relaunch(app, route: "task:Start Piranesi", screen: "screen.taskDetail")
        // An existing selection stays removable after its list is archived.
        app.buttons["detail.more"].tap()
        XCTAssertTrue(app.buttons["Take off Today"].waitForExistence(timeout: 5))
        app.buttons["Take off Today"].tap()
        snapshot("detail-archived-today-disabled")
        // Archived tasks can't promise to appear on Today again.
        app.buttons["detail.more"].tap()
        XCTAssertTrue(app.buttons["Task history"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Plan for today"].exists)
        XCTAssertFalse(app.buttons["Take off Today"].exists)
        app.dismissMenu()

        relaunch(app, route: "task:Start Piranesi", screen: "screen.taskDetail")
        XCTAssertFalse(app.detailIsPlannedForToday())
        XCTAssertTrue(app.detailHasNoDueDate, "Changing Today membership preserves the due date")
    }

    @MainActor
    private func relaunch(_ app: XCUIApplication, route: String, screen: String) {
        app.launchEnvironment["OpenlistOpenRoute"] = route
        app.launch()
        app.waitForScreen(screen, timeout: 30)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        let top = app.statusBars.firstMatch.exists ? app.statusBars.firstMatch.frame.maxY : app.frame.minY
        for _ in 0..<16 {
            let dock = app.buttons["detail.start"]
            let bottom = dock.exists ? dock.frame.minY : app.frame.maxY
            if element.isHittable, element.frame.minY >= top, element.frame.maxY <= bottom { return }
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
        XCTFail("The task detail control must be reachable above its action dock: \(element)")
    }

    @MainActor
    private func waitForTitle(_ title: String, in app: XCUIApplication) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", title),
                                                   object: app.textFields["detail.title"])
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 5), .completed)
    }

    @MainActor
    private func snapshot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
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
