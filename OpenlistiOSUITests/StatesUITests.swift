//
//  StatesUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// When things don't work (MacStates, as the iPhone shows them): the
/// microphone off, the calendar not allowed yet, offline, and a sync
/// conflict, each from a review session's stand-in.
@MainActor
final class StatesUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ route: String, _ environment: [String: String] = [:]) -> XCUIApplication {
        var variables = environment
        variables["OpenlistOpenRoute"] = route
        let app = XCUIApplication.reviewSession(environment: variables)
        app.launch()
        return app
    }

    /// Voice with the microphone off says "Openlist can't hear you" in its
    /// place; Type instead opens New task for the same place.
    func testTheMicrophoneOffSaysSoAndTypesInstead() {
        let app = launch("voice", ["OpenlistMicrophone": "off"])
        let sheet = app.screen("states.micOff")
        XCTAssertTrue(sheet.waitForExistence(timeout: 30), "Voice with the microphone off shows Openlist can't hear you")
        XCTAssertTrue(app.staticTexts["Openlist can’t hear you"].exists)
        XCTAssertTrue(app.staticTexts["Microphone access is off. Speech stays on this iPhone either way."].exists)
        XCTAssertFalse(app.screen("screen.voice").exists, "Voice doesn't listen with the microphone off")
        XCTAssertTrue(app.buttons["states.micOff.settings"].exists, "Open Settings is offered")
        app.buttons["states.micOff.type"].tap()
        XCTAssertTrue(app.screen("screen.capture").waitForExistence(timeout: 10), "Type instead opens New task")
    }

    /// The + held with the microphone off says so too, and Capture's mic
    /// comes back to its field.
    func testCapturesMicWithTheMicrophoneOffComesBackToTheField() {
        let app = launch("capture", ["OpenlistMicrophone": "off"])
        XCTAssertTrue(app.screen("screen.capture").waitForExistence(timeout: 30))
        let mic = app.buttons["capture.voice"]
        XCTAssertTrue(mic.waitForExistence(timeout: 5), "Capture has a mic")
        mic.tap()
        XCTAssertTrue(app.screen("states.micOff").waitForExistence(timeout: 10), "Capture's mic says the microphone is off")
        app.buttons["states.micOff.type"].tap()
        XCTAssertTrue(app.screen("screen.capture").waitForExistence(timeout: 10), "Type instead comes back to Capture")
        XCTAssertFalse(app.screen("states.micOff").exists)
    }

    /// With no calendar allowed, the Calendar page and Today ask for it,
    /// and the Calendar still shows its days and their tasks.
    func testTheCalendarAsksBeforeShowingEvents() {
        let app = launch("calendar", ["OpenlistReviewMeetings": "NO"])
        XCTAssertTrue(app.screen("screen.calendar").waitForExistence(timeout: 30))
        XCTAssertTrue(app.screen("states.calendar").waitForExistence(timeout: 5), "Calendar asks for the calendar")
        XCTAssertTrue(app.staticTexts["See your events next to your tasks"].exists)
        XCTAssertTrue(app.buttons["states.allowCalendar"].exists)
        XCTAssertTrue(app.buttons["calendar.day.0"].exists, "The days still show, with their tasks")
        XCTAssertTrue(app.buttons["calendar.new"].exists, "…and the page's + still adds")
        app.dock("today").tap()
        XCTAssertTrue(app.screen("screen.today").waitForExistence(timeout: 10))
        XCTAssertTrue(app.screen("states.calendar").waitForExistence(timeout: 5), "Today asks where its events would be")
    }

    /// The fixture's calendar is allowed: no state, the days show.
    func testAnAllowedCalendarShowsItsDays() {
        let app = launch("calendar")
        XCTAssertTrue(app.screen("screen.calendar").waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["calendar.day.0"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.screen("states.calendar").exists)
    }

    /// Offline, the quiet line sits under the list.
    func testOfflineSaysSoUnderTheList() {
        let app = launch("list:Reading", ["OpenlistReviewOffline": "1"])
        let line = app.screen("states.offline")
        XCTAssertTrue(line.waitForExistence(timeout: 30), "The Offline line shows under the list")
        XCTAssertTrue(app.staticTexts["Offline. Changes are saved here and sync when you’re back."].exists)
    }

    /// A sync conflict is offered on Today: Keep selected waits for a pick,
    /// then keeps it.
    func testAConflictIsOfferedAndSettled() {
        let app = launch("conflict")
        let sheet = app.screen("states.conflict")
        XCTAssertTrue(sheet.waitForExistence(timeout: 30), "Today offers the conflict")
        XCTAssertTrue(app.staticTexts["Changed on two devices"].exists)
        let keep = app.buttons["states.conflict.keep"]
        XCTAssertFalse(keep.isEnabled, "Keep selected waits for a version to be picked")
        let mine = app.buttons["states.conflict.local"]
        XCTAssertTrue(mine.label.hasPrefix("This iPhone · 09:43"), "This iPhone's version says so: \(mine.label)")
        XCTAssertTrue(app.buttons["states.conflict.remote"].label.hasPrefix("iPhone · 09:41"))
        mine.tap()
        XCTAssertTrue(keep.isEnabled)
        keep.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "Keep selected settles it")
        XCTAssertTrue(app.staticTexts["Kept the selected version"].waitForExistence(timeout: 5))
    }
}
