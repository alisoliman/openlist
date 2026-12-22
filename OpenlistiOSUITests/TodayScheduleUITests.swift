//
//  TodayScheduleUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// Today's events and Up next (`PhoneToday`), and the day's hours in
/// Calendar in the Mac's look: what's on now and next, a meeting's details
/// on a long press, Fit for the tasks with no time yet, and a block's
/// checkbox. With `OPENLIST_SHOTS_DIR` in the runner's environment
/// (`TEST_RUNNER_OPENLIST_SHOTS_DIR` through xcodebuild) each state is saved
/// there, in the appearance `OPENLIST_SHOTS_APPEARANCE` names (light unless
/// it says dark).
final class TodayScheduleUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Today lists the day's meetings as lines, offers the Inbox's captures
    /// to file, and leads with the running work, whose ▶ goes back to
    /// focus. The hours draw the day as the Mac does; a block's checkbox
    /// ticks its task, and Fit gives today's tasks with no time a slot.
    @MainActor
    func testEventsUpNextTheHoursAndFit() {
        let app = launch()
        XCTAssertTrue(app.descendants(matching: .any)["today.events"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.element(beginningWith: "09:30, Team standup").exists)
        XCTAssertTrue(app.element(beginningWith: "14:00, Design sync").exists)
        XCTAssertEqual(app.buttons["today.toFile"].label, "6 tasks to file")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Now · '")).firstMatch.exists)
        XCTAssertTrue(app.element(beginningWith: "Now · 50 min left").exists || app.element(beginningWith: "Now · ").exists)
        let play = app.buttons["today.upNext.play"]
        XCTAssertEqual(play.label, "Back to focus")
        snap(app, "today-running-work")
        play.tap()
        app.waitForScreen("screen.working")
        app.buttons["working.close"].tap()
        app.waitForScreenToClose("screen.working")

        app.openHours()
        XCTAssertTrue(app.element(beginningWith: "Design sync, meeting, 14:00 to 15:00, Studio, 3rd floor").exists)
        XCTAssertTrue(app.element(beginningWith: "Team standup, meeting, 09:30 to 09:45").exists)
        let priya = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Write interview feedback for Priya, 11:30 to 11:50, next'"))
            .firstMatch
        XCTAssertTrue(priya.exists)
        snap(app, "timeline")
        // The checkbox at the block's start ticks it, with Undo.
        priya.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 14, dy: 0)).tap()
        let tray = app.screen("tray")
        XCTAssertTrue(tray.waitForExistence(timeout: 5))
        XCTAssertTrue(tray.staticTexts["Completed “Write interview feedback for Priya”"].exists)
        app.buttons["tray.action"].tap()

        let fit = app.buttons["timeline.toPlan"]
        XCTAssertTrue(fit.waitForExistence(timeout: 5))
        fit.tap()
        XCTAssertTrue(app.screen("tray").staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Planned '"))
            .firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(fit.waitForNonExistence(timeout: 5), "Fitted, the tasks have their time")
        snap(app, "timeline-fitted")
    }

    /// With the work done, Up next names the next planned session, its time
    /// and length, and ▶ starts it.
    @MainActor
    func testUpNextNamesTheNextSession() {
        let app = launch(route: "working")
        finishTheWork(in: app)
        let next = app.element(beginningWith: "Next · 11:30 · 20 min")
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertTrue(app.element(beginningWith: "Next · 11:30 · 20 min, Write interview feedback for Priya").exists)
        XCTAssertEqual(app.buttons["today.upNext.play"].label, "Start focus, 20 minutes")
        snap(app, "today-up-next")
        app.buttons["today.upNext.play"].tap()
        app.waitForScreen("screen.working")
    }

    /// A meeting's details on a long press in the hours, where slots gone by
    /// are missed.
    @MainActor
    func testAMeetingsDetailsOnALongPress() {
        let app = launch(now: "2026-09-23T13:50:00")
        app.openHours()
        let meeting = app.element(beginningWith: "Design sync, meeting, 14:00 to 15:00")
        XCTAssertTrue(meeting.waitForExistence(timeout: 5))
        XCTAssertTrue(app.element(beginningWith: "Write interview feedback for Priya, missed, carried forward").exists)
        snap(app, "timeline-missed-and-meetings")
        meeting.press(forDuration: 1.2)
        let open = app.buttons["Open in Calendar"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        snap(app, "timeline-meeting-preview")
        // Away from the menu and its preview (the week strip), so it closes
        // without leaving the app.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)).tap()
        XCTAssertTrue(open.waitForNonExistence(timeout: 5))
    }

    /// With the work done, the slot on now is the focus to start.
    @MainActor
    func testASlotOnNowOffersStart() {
        let app = launch(now: "2026-09-23T13:15:00", route: "working")
        finishTheWork(in: app)
        let now = app.element(beginningWith: "Now · until 13:30, Update the design role scorecard")
        XCTAssertTrue(now.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["today.upNext.play"].label, "Start focus")
        snap(app, "today-now-slot")
    }

    /// A busy day folds (`TodayEvents`): at 10:40 three of its eleven
    /// meetings are over, so the next three show with "5 more · 3 earlier";
    /// opened, the whole day shows, those over quieter; and Show events in
    /// ⋯ hides them all.
    @MainActor
    func testABusyDayFoldsItsEvents() {
        let app = launch(environment: ["OpenlistBusyDay": "1"])
        let more = app.buttons["today.events.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        XCTAssertEqual(more.label, "Show 5 more events and 3 earlier")
        XCTAssertTrue(app.element(beginningWith: "11:00, 1:1 with Mika").exists)
        XCTAssertFalse(app.element(beginningWith: "18:30, Dinner at Kikunoi").exists)
        XCTAssertFalse(app.element(beginningWith: "08:00, Gym with Jun").exists)
        snap(app, "today-busy-folded")

        more.tap()
        XCTAssertTrue(app.element(beginningWith: "18:30, Dinner at Kikunoi").waitForExistence(timeout: 5))
        XCTAssertTrue(app.element(beginningWith: "08:00, Gym with Jun, over").exists)
        XCTAssertEqual(more.label, "Show fewer events")
        snap(app, "today-busy-open")

        // Show less folds it again.
        more.tap()
        XCTAssertTrue(app.element(beginningWith: "18:30, Dinner at Kikunoi").waitForNonExistence(timeout: 5))
        XCTAssertEqual(more.label, "Show 5 more events and 3 earlier")

        let events = app.descendants(matching: .any)["today.events"]
        app.pickFromMenu("today.options", "Show events")
        XCTAssertTrue(events.waitForNonExistence(timeout: 5))

        // Settings' switch is the same setting, and Today follows it as soon
        // as Settings closes.
        app.openSettings()
        let line = app.switches["settings.todayEvents"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertEqual(line.value as? String, "0")
        line.tap()
        let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: line)
        XCTAssertEqual(XCTWaiter().wait(for: [on], timeout: 5), .completed, "Events on Today turns on")
        app.buttons["settings.done"].tap()
        XCTAssertTrue(events.waitForExistence(timeout: 3))
    }

    /// Once the day's work is done and no calendar has anything, Today
    /// shows neither events nor Up next.
    @MainActor
    func testNothingElseToday() {
        let app = launch(now: "2026-09-23T21:30:00", route: "working", environment: ["OpenlistReviewMeetings": "none"])
        finishTheWork(in: app)
        XCTAssertTrue(app.buttons["today.toFile"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["today.upNext"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["today.events"].exists)
        snap(app, "today-empty")
    }

    // MARK: Helpers

    /// Working's Done, then back on Today.
    @MainActor
    private func finishTheWork(in app: XCUIApplication) {
        app.waitForScreen("screen.working", timeout: 45)
        app.buttons["working.done"].tap()
        app.waitForScreenToClose("screen.working")
        app.waitForScreen("screen.today")
    }

    private var appearance: String {
        ProcessInfo.processInfo.environment["OPENLIST_SHOTS_APPEARANCE"] == "dark" ? "dark" : "light"
    }

    @MainActor
    private func launch(now: String = XCUIApplication.mockupNow, route: String? = nil,
                        environment: [String: String] = [:]) -> XCUIApplication {
        var variables = environment
        if let route { variables["OpenlistOpenRoute"] = route }
        let app = XCUIApplication.reviewSession(now: now, environment: variables)
        app.launchArguments += ["-settings.appearance", appearance]
        app.launch()
        // The first launch after the simulator boots can be slow.
        if route == nil { app.waitForScreen("screen.today", timeout: 45) }
        return app
    }

    /// The screen now, attached to the test and, with a folder given, saved.
    @MainActor
    private func snap(_ app: XCUIApplication, _ name: String) {
        // Let springs and the tray settle.
        usleep(800_000)
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = "\(appearance)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["OPENLIST_SHOTS_DIR"], !folder.isEmpty {
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(appearance)-\(name).png")
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: url)
        }
    }
}
