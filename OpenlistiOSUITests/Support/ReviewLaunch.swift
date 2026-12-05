//
//  ReviewLaunch.swift
//  OpenlistiOSUITests
//

import Foundation
import XCTest

@MainActor
private enum ReviewLaunchState {
    static var hasResolvedInitialProcess = false
}

extension XCUIApplication {
    /// The mockups' moment, which the app's fixture is written for
    /// (OpenlistiOS/Fixtures/PhoneFixture.swift).
    static let mockupNow = "2026-09-23T10:40:00"

    /// A day of September 2026 as the Timeline and Activity name it, in
    /// the device's own order: "Wednesday 23 September", or "Wednesday,
    /// September 23" (`OLFormat.eyebrowDate`).
    static func fixtureDay(_ day: Int) -> String {
        let calendar = Calendar.current
        let date = calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: 12))!
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return formatter.string(from: date)
    }

    /// The app in a fresh review session: its own store, media and defaults,
    /// iCloud off, no system notifications, and the iPhone fixture seeded
    /// (Shared/ReviewSession.swift reads the variable in Debug builds only).
    /// `now`, an ISO 8601 date, pins the fixture's clock. The tray keeps each
    /// message until it's dismissed or replaced (`OpenlistTraysStay`), as a
    /// loaded simulator can take longer than a message's seconds to reach it.
    static func reviewSession(now: String? = mockupNow, environment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        // A new runner can initially report a stale .notRunning state for
        // the target Xcode prepared. Explicitly end it before configuring
        // this launch, so fixture variables and Dynamic Type arguments apply.
        app.terminateInBackground()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "The previous app instance must end before configuring a review session")
        if !ReviewLaunchState.hasResolvedInitialProcess {
            // Xcode can leave its prepared app running while a fresh UI
            // runner reports PID 0. The first launch resolves that process
            // but may only activate it, ignoring this session's environment.
            // Once its PID is known, terminate it so the caller's launch
            // applies the fixture, route and any accessibility arguments.
            // It gets a session of its own: where no prepared app is running
            // (a freshly booted simulator), this launch starts the app for
            // real, and in the caller's session it would seed the fixture
            // and take the work it starts as its latest step, leaving the
            // caller's launch a library already seeded and no step to undo.
            app.launchEnvironment = ["OpenlistReviewSession": "UITest-\(UUID().uuidString)"]
            app.launch()
            app.terminateInBackground()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
            ReviewLaunchState.hasResolvedInitialProcess = true
        }
        var variables = ["OpenlistReviewSession": "UITest-\(UUID().uuidString)", "OpenlistTraysStay": "1"]
        if let now { variables["OpenlistFixtureNow"] = now }
        variables.merge(environment) { _, supplied in supplied }
        app.launchEnvironment = variables
        return app
    }

    /// Ends the app the way iOS does, from the background: Home first, then
    /// the end. An app ended in front, as `terminate()` alone does, can make
    /// the simulator's SpringBoard drop its scene from the app switcher (it
    /// logs "Unable to retrieve any SBDeviceApplicationSceneEntity") without
    /// the app's scene session going with it. From then on that simulator
    /// never hands the app its saved scene state again, so a later test of
    /// the place coming back after the system ends the app fails, however
    /// the app saved it.
    func terminateInBackground(file: StaticString = #filePath, line: UInt = #line) {
        if state == .runningForeground {
            for _ in 0..<2 {
                XCUIDevice.shared.press(.home)
                // A predicate on the app captures its accessibility hierarchy,
                // which can stall after Home. Wait for the process state itself.
                if isBackgroundedOrStopped || wait(for: .runningBackground, timeout: 5) || isBackgroundedOrStopped {
                    break
                }
            }
            guard isBackgroundedOrStopped else {
                XCTFail("Home did not background Openlist (state \(state.rawValue))", file: file, line: line)
                return
            }
        }
        terminate()
    }

    private var isBackgroundedOrStopped: Bool {
        switch state {
        case .runningBackground, .runningBackgroundSuspended, .notRunning: true
        default: false
        }
    }

    /// A screen by its route's identifier ("screen.today"), whatever its type.
    func screen(_ identifier: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// One of the dock's buttons: "today", "inbox", "lists" or "capture".
    func dock(_ item: String) -> XCUIElement {
        buttons["dock.\(item)"]
    }

    /// Waits for `identifier`'s screen, failing the test with its name if it
    /// never appears.
    @discardableResult
    func waitForScreen(_ identifier: String, timeout: TimeInterval = 10,
                       file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = screen(identifier)
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "\(identifier) did not appear", file: file, line: line)
        return element
    }

    /// Waits until `identifier`'s screen has gone.
    func waitForScreenToClose(_ identifier: String, timeout: TimeInterval = 10,
                              file: StaticString = #filePath, line: UInt = #line) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: screen(identifier))
        guard XCTWaiter().wait(for: [gone], timeout: timeout) != .completed else { return }
        // A dismissed sheet can linger in the accessibility tree after it has
        // left the screen (a CI recording showed Today while Capture still
        // "existed" ten seconds on); what can't be touched has closed.
        XCTAssertFalse(screen(identifier).isHittable, "\(identifier) is still open", file: file, line: line)
    }

    /// Puts the tray's message away with a swipe down, as a person would
    /// when it covers what they want next: in UI tests a message stays until
    /// it's dismissed (`OpenlistTraysStay`).
    func dismissTray(file: StaticString = #filePath, line: UInt = #line) {
        // The tray is an "Other"; the dock's Inbox symbol is named "tray" too.
        let trays = otherElements.matching(identifier: "tray")
        guard let tray = trays.allElementsBoundByIndex.last(where: \.isHittable) else {
            return XCTFail("No tray message to put away", file: file, line: line)
        }
        let start = tray.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 80)))
        XCTAssertTrue(trays.firstMatch.waitForNonExistence(timeout: 5), "The tray's message is still up", file: file, line: line)
    }
}
