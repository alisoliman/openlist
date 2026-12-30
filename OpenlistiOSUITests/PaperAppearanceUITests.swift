//
//  PaperAppearanceUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// Check reachability in light and dark appearances and at accessibility XXXL.
/// The full visual gallery lives in Tools/capture-screens.sh.
final class PaperAppearanceUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testLightAppearanceAcrossTheJourney() {
        let app = makeApp(appearance: "light")
        open("today", screen: "today", in: app)
        XCTAssertTrue(app.buttons["today.options"].isHittable)
        XCTAssertTrue(app.buttons["today.toFile"].isHittable)
        snapshot(app, "paper-light-today-top")
        XCTAssertTrue(app.dock("capture").isHittable)
        XCTAssertEqual(app.frame.maxY - app.dock("capture").frame.maxY, 28, accuracy: 2,
                       "The capture dock floats 28 points above the screen edge on every iPhone")
        reveal(app.buttons["today.done"], in: app)
        snapshot(app, "paper-light-today-lower")

        open("task:Book the ryokan", screen: "taskDetail", in: app)
        snapshot(app, "paper-light-task-detail")
        let start = app.buttons["detail.start"]
        XCTAssertTrue(start.isHittable)
        XCTAssertEqual(app.frame.maxY - start.frame.maxY, 34, accuracy: 2,
                       "The task's foot stands 34 points above the screen's edge, as PhoneTask draws it")

        open("settings", screen: "settings", in: app)
        snapshot(app, "paper-light-settings")
        app.openSwipeSettings()
        reveal(app.buttons["settings.swipe.right"], in: app)
        XCTAssertTrue(app.buttons["settings.swipe.left"].exists)
        snapshot(app, "paper-light-settings-swipes")
    }

    @MainActor
    func testDarkAppearanceAndReduceMotionActions() {
        // Reduce Motion follows the system's; the launch argument stands in.
        let app = makeApp(appearance: "dark", reducesMotion: true)
        app.launchArguments += ["-settings.undoDwellSeconds", "8"]
        open("today", screen: "today", in: app)
        snapshot(app, "paper-dark-today")
        app.buttons["today.upNext.play"].tap()
        app.waitForScreen("screen.working")
        app.buttons["working.close"].tap()
        app.waitForScreenToClose("screen.working")
        let task = app.buttons["Fix the dripping bathroom tap"]
        reveal(task, in: app)
        task.tap()
        app.waitForScreen("screen.taskDetail")
        app.buttons["Back to Today"].tap()
        app.waitForScreen("screen.today")
        let complete = app.buttons["Complete Fix the dripping bathroom tap"]
        reveal(complete, in: app)
        complete.tap()
        // The row's own countdown holds the Undo (`PhoneComplete`).
        let undo = app.buttons["Undo completing Fix the dripping bathroom tap"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        snapshot(app, "paper-dark-reduce-motion-undo")
        undo.tap()
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        for place in ["inbox", "lists", "calendar"] {
            app.dock(place).tap()
            app.waitForScreen("screen.\(place)")
        }
        XCTAssertTrue(app.dock("calendar").isSelected)
        snapshot(app, "paper-dark-agenda")
        app.withoutAnimationWait {
            let start = Date()
            app.buttons["calendar.day.0"].tap()
            frames("calendar-day-reduced", since: start, for: 0.9)
        }
        app.waitForScreen("screen.timeline")
        snapshot(app, "paper-dark-hours")
        app.buttons["timeline.days"].tap()
        XCTAssertTrue(app.buttons["calendar.day.0"].wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    @MainActor
    func testAccessibilityXXXLKeepsEssentialControlsReachable() {
        let app = makeApp(appearance: "light", largeType: true)
        open("today", screen: "today", in: app)
        // The large title grows with the text size.
        let title = app.staticTexts["Today"].firstMatch
        XCTAssertGreaterThan(title.frame.height, 60, "The accessibility XXXL launch argument must enlarge the title; default-size captures do not verify large text")
        XCTAssertTrue(app.buttons["today.options"].isHittable)
        snapshot(app, "paper-xxxl-today-top")
        reveal(app.buttons["today.done"], in: app)
        assertHorizontallyContained(app.buttons["today.done"], in: app)
        snapshot(app, "paper-xxxl-today-lower")
        let add = app.dock("capture")
        assertHorizontallyContained(add, in: app)
        add.tap()
        app.waitForScreen("screen.capture")
        XCTAssertTrue(app.textViews["capture.field"].waitForExistence(timeout: 5))
        snapshot(app, "paper-xxxl-capture-open")
        app.swipeCaptureDown()
        app.waitForScreenToClose("screen.capture")

        app.dock("upcoming").tap()
        app.waitForScreen("screen.upcoming")
        let periods = app.buttons["upcoming.period"]
        XCTAssertTrue(periods.isHittable)
        assertHorizontallyContained(periods, in: app)
        let filters = app.buttons["upcoming.filters"]
        XCTAssertTrue(filters.isHittable)
        assertHorizontallyContained(filters, in: app)
        snapshot(app, "paper-xxxl-week")
        let date = app.buttons["upcoming.date"]
        XCTAssertFalse(date.exists)
        filters.tap()
        reveal(date, in: app)
        assertHorizontallyContained(date, in: app)
        XCTAssertTrue(date.label.contains("All days"))
        app.pickFromMenu("upcoming.date", "Today")
        XCTAssertTrue(date.label.contains("Today"))
        let clear = app.buttons["upcoming.clear"].firstMatch
        reveal(clear, in: app)
        clear.tap()
        reveal(periods, in: app)
        app.pickFromMenu("upcoming.period", "Someday")
        let flagged = app.buttons["upcoming.flagged"]
        reveal(flagged, in: app)
        assertHorizontallyContained(flagged, in: app)
        flagged.tap()
        XCTAssertTrue(flagged.isSelected)
        app.buttons["upcoming.clear"].firstMatch.tap()
        XCTAssertFalse(flagged.isSelected)
        app.dock("calendar").tap()
        app.waitForScreen("screen.calendar")
        XCTAssertTrue(app.pageBarButton("calendar.new").isHittable)
        snapshot(app, "paper-xxxl-calendar")
        let day = app.buttons["calendar.dayView"]
        assertHorizontallyContained(day, in: app)
        day.tap()
        app.waitForScreen("screen.timeline")
        let agenda = app.buttons["timeline.days"]
        assertHorizontallyContained(agenda, in: app)
        snapshot(app, "paper-xxxl-day")
        agenda.tap()
        app.waitForScreen("screen.calendar")

        app.openInbox()
        snapshot(app, "paper-xxxl-inbox")
        let file = app.buttons["inbox.triage"]
        XCTAssertTrue(file.isHittable)
        assertHorizontallyContained(file, in: app)
        XCTAssertGreaterThanOrEqual(file.frame.minY, app.staticTexts["Inbox"].firstMatch.frame.maxY)
        assertHorizontallyContained(app.buttons["Move Send Jun the photos from Nara to a list"], in: app)

        app.dock("lists").tap()
        app.waitForScreen("screen.lists")
        snapshot(app, "paper-xxxl-lists-cards")
        assertHorizontallyContained(app.buttons["lists.new"], in: app)

        open("task:Book the ryokan", screen: "taskDetail", in: app)
        snapshot(app, "paper-xxxl-task-detail")
        let start = app.buttons["detail.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertEqual(start.label, "Start focus")
        XCTAssertTrue(start.isHittable)
        assertHorizontallyContained(start, in: app)
        XCTAssertGreaterThanOrEqual(start.frame.minY, app.frame.minY)
        XCTAssertLessThanOrEqual(start.frame.maxY, app.frame.maxY)
        start.tap()
        app.waitForScreen("screen.working")
        let task = app.buttons["focus.task"]
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        XCTAssertEqual(task.label, "Book the ryokan")
        let pause = app.buttons["working.pause"]
        let footer = app.buttons.matching(NSPredicate(format: "identifier == 'focus.step' OR identifier == 'working.done'")).firstMatch
        XCTAssertTrue(footer.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(pause.frame.maxY, footer.frame.minY, "Pause fits above the step without scrolling")
        let timer = app.descendants(matching: .any)["focus.timer"]
        XCTAssertLessThanOrEqual(timer.frame.maxY, pause.frame.minY, "The countdown fits above Pause")
        XCTAssertEqual(pause.label, "Pause")
        XCTAssertTrue(pause.isHittable)
        assertHorizontallyContained(pause, in: app)
        snapshot(app, "paper-xxxl-working")
        pause.tap()
        XCTAssertTrue(pause.wait(for: \.label, toEqual: "Resume", timeout: 5))
        XCTAssertTrue(pause.isHittable)
        // The task's page opens over Focus.
        reveal(task, in: app)
        task.tap()
        app.waitForScreen("screen.taskDetail")
        let titleField = app.textFields.matching(identifier: "detail.title").allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertEqual(titleField?.value as? String, "Book the ryokan")

        open("settings", screen: "settings", in: app)
        snapshot(app, "paper-xxxl-settings")
        app.openSwipeSettings()
        let first = app.buttons["settings.swipe.right"]
        reveal(first, in: app)
        assertHorizontallyContained(first, in: app)
        snapshot(app, "paper-xxxl-settings-swipes")
        first.tap()
        // The menu's Done, not Settings' own.
        let done = app.buttons.matching(NSPredicate(format: "label == 'Done' AND NOT (identifier BEGINSWITH 'settings.')"))
        XCTAssertTrue(done.firstMatch.waitForExistence(timeout: 5))
        (done.allElementsBoundByIndex.last(where: \.isHittable) ?? done.firstMatch).tap()
        XCTAssertTrue(first.label.contains("Done"))
    }

    @MainActor
    private func makeApp(appearance: String, largeType: Bool = false, reducesMotion: Bool = false) -> XCUIApplication {
        let app = XCUIApplication.reviewSession()
        // Foundation's launch-argument domain also applies to the review
        // defaults suite, so the production preference selects the scheme.
        app.launchArguments += ["-settings.appearance", appearance]
        if reducesMotion { app.launchArguments += ["-settings.reducesMotion", "YES"] }
        if largeType {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        return app
    }

    @MainActor
    private func open(_ route: String, screen: String, in app: XCUIApplication) {
        app.launchEnvironment["OpenlistOpenRoute"] = route
        app.launch()
        app.waitForScreen("screen.\(screen)", timeout: 45)
        if route == "today" {
            // The day's share done is the dock's Today ring's value.
            let counted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '18% done'"),
                                                    object: app.dock("today"))
            let seeded = XCTWaiter().wait(for: [counted], timeout: 10) == .completed
            if !seeded { reviewShot(app, "paper-invalid-fixture-launch", onFailure: true) }
            XCTAssertTrue(seeded, "The visual review must use the pinned fixture date. \(app.debugDescription)")
        }
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        // Accessibility can report a partially visible row as hittable even
        // when its tap point is under the floating dock. Reveal the whole
        // control before touching it, as a person scrolling the page would.
        var view = app.frame
        let dock = app.dock("capture")
        if dock.exists {
            view.size.height = min(view.maxY, dock.frame.minY) - view.minY
        }
        // A swipe's fling can carry a large-type control from below the
        // screen to above it between looks. These drags stop before lifting,
        // so the page moves by the drag alone, never so far that the control
        // could pass the screen unseen, and back if it's above.
        let centre = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let reach = view.height / 2 - 60
        for _ in 0..<30 {
            let frame = element.exists ? element.frame : .zero
            if !frame.isEmpty, view.contains(frame), element.isHittable { return }
            let step = frame.isEmpty ? reach : min(reach, max(60, view.height - frame.height - 40))
            let distance = !frame.isEmpty && frame.minY < view.minY
                ? min(step, view.minY - frame.minY + 16)
                : -min(step, frame.isEmpty ? step : max(60, frame.maxY - view.maxY + 16))
            centre.press(forDuration: 0.05, thenDragTo: centre.withOffset(CGVector(dx: 0, dy: distance)),
                         withVelocity: .fast, thenHoldForDuration: 0.25)
        }
        XCTFail("The whole control must be visible above the dock before tapping: \(element.frame)")
    }

    @MainActor
    private func assertHorizontallyContained(_ element: XCUIElement, in app: XCUIApplication) {
        let control = element.frame
        let screen = app.frame
        XCTAssertGreaterThanOrEqual(control.minX, screen.minX - 1)
        XCTAssertLessThanOrEqual(control.maxX, screen.maxX + 1)
        XCTAssertGreaterThanOrEqual(control.height, 44)
    }

    @MainActor
    private func snapshot(_ app: XCUIApplication, _ name: String) {
        reviewShot(app, name, settle: 350_000)
    }
}
