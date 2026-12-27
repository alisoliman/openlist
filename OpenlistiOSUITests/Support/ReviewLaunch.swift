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

extension XCTestCase {
    /// Xcode and explicit exports keep the review pictures. The command-line
    /// checks only need failure diagnostics and images used by assertions.
    @MainActor
    func reviewShot(_ app: XCUIApplication?, _ name: String, settle: UInt32 = 0, onFailure: Bool = false) {
        let env = ProcessInfo.processInfo.environment
        let folder = env["OPENLIST_SHOTS_DIR"] ?? ""
        guard onFailure || !folder.isEmpty || env["OPENLIST_SKIP_REVIEW_SHOTS"] != "1" else { return }
        if settle > 0 { usleep(settle) }
        // Use the entire display for system UI and rotated iPad windows.
        let shot = app?.screenshot() ?? XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if !folder.isEmpty {
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: url)
        }
    }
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

    /// A day of 2026 on a date or deadline chip ("30 Oct"), in the device's language.
    static func fixtureDayMonth(month: Int, day: Int) -> String {
        let calendar = Calendar.current
        let date = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = .current
        formatter.dateFormat = "d MMM"
        return formatter.string(from: date)
    }

    /// The app in a fresh review session: its own store, media and defaults,
    /// iCloud off, no system notifications, and the iPhone fixture seeded
    /// (Shared/ReviewSession.swift reads the variable in Debug builds only).
    /// `now`, an ISO 8601 date, pins the fixture's clock. The tray keeps each
    /// message until it's dismissed or replaced (`OpenlistTraysStay`), as a
    /// loaded simulator can take longer than a message's seconds to reach it.
    static func reviewSession(now: String? = mockupNow, environment: [String: String] = [:],
                              preservingSystemScene: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        if preservingSystemScene {
            // Activate resolves Xcode's prepared process without replacing it.
            // If none exists it launches with a disposable fixture. End it as
            // iOS would, so even this setup leaves SpringBoard's scene intact.
            app.launchEnvironment = ["OpenlistReviewSession": "UITest-\(UUID().uuidString)"]
            app.activate()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            app.terminateAfterGoingHome()
            ReviewLaunchState.hasResolvedInitialProcess = true
        } else {
            app.terminate()
            if !ReviewLaunchState.hasResolvedInitialProcess {
                // A fresh runner can report PID 0 for Xcode's prepared app.
                // Its first launch resolves that process. Use a disposable
                // fixture so the real session retains its initial undo step.
                app.launchEnvironment = ["OpenlistReviewSession": "UITest-\(UUID().uuidString)"]
                app.launch()
                app.terminate()
                ReviewLaunchState.hasResolvedInitialProcess = true
            }
        }
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "The previous app instance must end before configuring a review session")
        var variables = ["OpenlistReviewSession": "UITest-\(UUID().uuidString)", "OpenlistTraysStay": "1"]
        if let now { variables["OpenlistFixtureNow"] = now }
        variables.merge(environment) { _, supplied in supplied }
        app.launchEnvironment = variables
        return app
    }

    /// Used only when checking restoration of an actual background scene.
    func terminateAfterGoingHome(file: StaticString = #filePath, line: UInt = #line) {
        XCUIDevice.shared.press(.home)
        // The scene is saved on entering the background. Give the app time
        // to suspend, but XCTest can keep the process running indefinitely.
        if wait(for: .runningBackground, timeout: 10) {
            _ = wait(for: .runningBackgroundSuspended, timeout: 3)
        }
        let background = state
        guard background == .runningBackground || background == .runningBackgroundSuspended else {
            XCTFail("The app must be in the background before the system ends it", file: file, line: line)
            return
        }
        terminate()
    }

    /// The Inbox icon also exposes the SF Symbol name "tray". Only a
    /// message container can hold an Undo action or cover another control.
    var trays: XCUIElementQuery { otherElements.matching(identifier: "tray") }

    func screen(_ identifier: String) -> XCUIElement {
        if identifier == "tray" { return trays.firstMatch }
        return descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// One of the dock’s places or its capture button.
    func dock(_ item: String) -> XCUIElement {
        buttons["dock.\(item)"]
    }

    func openInbox(file: StaticString = #filePath, line: UInt = #line) {
        dock("inbox").tap()
        waitForScreen("screen.inbox", file: file, line: line)
    }

    /// The panel can already be open when returning from a task or capture.
    func openUpcomingFilters(file: StaticString = #filePath, line: UInt = #line) {
        let toggle = buttons["upcoming.filters"]
        XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 5), file: file, line: line)
        let lists = buttons["upcoming.lists"]
        if !lists.exists { toggle.tap() }
        XCTAssertTrue(lists.waitForExistence(timeout: 5), "Upcoming filters did not open", file: file, line: line)
    }

    /// After scrolling, the page and its compact bar can both expose the
    /// same button to XCTest. Tap the copy the user can reach.
    func pageBarButton(_ identifier: String) -> XCUIElement {
        let matches = buttons.matching(identifier: identifier)
        return matches.allElementsBoundByIndex.last(where: \.isHittable) ?? matches.firstMatch
    }

    /// XCTest can wait a minute for each touch in a system context menu on
    /// iOS 27. Skip its animation wait only while opening and using the menu.
    /// This switch is private. Keep ordinary waits if XCTest doesn't offer it.
    func withSystemContextMenu(_ interact: () -> Void) {
        let key = "idleAnimationWaitEnabled"
        let canSet = responds(to: NSSelectorFromString("setIdleAnimationWaitEnabled:"))
        let canRead = responds(to: NSSelectorFromString(key))
            || responds(to: NSSelectorFromString("isIdleAnimationWaitEnabled"))
        let waits = canSet && canRead ? value(forKey: key) as? Bool : nil
        if waits == true { setValue(false, forKey: key) }
        defer { if waits == true { setValue(true, forKey: key) } }
        interact()
    }

    /// An item of a page's ⋯ menu (`today.options`,
    /// `list.options`, `inbox.more`), by its title.
    func pickFromMenu(_ menu: String, _ item: String, file: StaticString = #filePath, line: UInt = #line) {
        pageBarButton(menu).tap()
        // The menu's item, not a button of the page under it by the same
        // name (the dock's Lists): the menu is drawn last, over the page.
        let matches = buttons.matching(NSPredicate(format: "label == %@ AND NOT (identifier BEGINSWITH 'dock.')", item))
        XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 5), "\(menu) has no \(item)", file: file, line: line)
        // At accessibility sizes a menu can scroll. Let XCTest reveal its
        // offscreen item, not the hidden keyboard shortcut underneath.
        let choices = matches.allElementsBoundByIndex
        let choice = choices.last(where: \.isHittable) ?? choices.last ?? matches.firstMatch
        choice.tap()
    }

    /// Waits for the Inbox's ink button to say how many captures wait:
    /// "File 6 tasks".
    @discardableResult
    func waitForInboxToFile(_ count: Int, timeout: TimeInterval = 5) -> Bool {
        let label = count == 1 ? "File 1 task" : "File \(count) tasks"
        return buttons["inbox.triage"].wait(for: \.label, toEqual: label, timeout: timeout)
    }

    /// Today's hours: Calendar, then today's name, which zooms into them.
    @discardableResult
    func openHours(file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        dock("calendar").tap()
        waitForScreen("screen.calendar", file: file, line: line)
        buttons["calendar.day.0"].tap()
        return waitForScreen("screen.timeline", file: file, line: line)
    }

    /// Puts an open menu away, as a tap beside it does.
    func dismissMenu() {
        // Low and to the left, clear of the menu hung from a ⋯ at the top
        // right; the tap that puts a menu away goes no further.
        coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.85)).tap()
    }

    /// Settings, from Today's ⋯.
    func openSettings(file: StaticString = #filePath, line: UInt = #line) {
        dock("today").tap()
        waitForScreen("screen.today", file: file, line: line)
        pickFromMenu("today.options", "Settings", file: file, line: line)
        waitForScreen("screen.settings", file: file, line: line)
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
        let element = screen(identifier)
        if element.waitForNonExistence(timeout: timeout) { return }
        // A dismissed sheet can linger in the accessibility tree after it has
        // left the screen (a CI recording showed Today while Capture still
        // "existed" ten seconds on); what can't be touched has closed.
        XCTAssertFalse(element.isHittable, "\(identifier) is still open", file: file, line: line)
    }

    /// Finish the review day's rows and its planned sessions. Up next is
    /// outside the list, so a screen with no checkboxes may still have work.
    func finishTodayFromFocus(file: StaticString = #filePath, line: UInt = #line) {
        let open = buttons.matching(NSPredicate(format: "label BEGINSWITH 'Complete '"))
        for _ in 0..<8 {
            waitForScreen("screen.working", timeout: 20, file: file, line: line)
            buttons["working.done"].tap()
            waitForScreenToClose("screen.working", file: file, line: line)
            waitForScreen("screen.today", file: file, line: line)
            for _ in 0..<50 {
                let rows = open.allElementsBoundByIndex
                if rows.isEmpty { break }
                guard let next = rows.first(where: { $0.exists && $0.frame.height > 1 }) else {
                    usleep(300_000)
                    continue
                }
                // A button behind the tray or dock may still report hittable.
                let messages = trays.allElementsBoundByIndex.filter(\.isHittable)
                var visible = frame
                visible.size.height = dock("capture").frame.minY - visible.minY
                if let row = rows.first(where: { row in
                    row.exists && row.frame.height > 1 && visible.contains(row.frame) && row.isHittable
                        && !messages.contains { $0.frame.intersects(row.frame) }
                }) {
                    row.tap()
                } else if !messages.isEmpty {
                    dismissTray(file: file, line: line)
                } else if next.frame.minY < visible.midY {
                    swipeDown()
                } else {
                    swipeUp()
                }
            }
            XCTAssertEqual(open.count, 0, "Today still has open rows", file: file, line: line)
            if trays.allElementsBoundByIndex.contains(where: \.isHittable) { dismissTray(file: file, line: line) }
            let play = buttons["today.upNext.play"]
            guard play.exists else { break }
            for _ in 0..<3 where !play.isHittable { swipeDown() }
            play.tap()
        }
        XCTAssertTrue(staticTexts["All done"].waitForExistence(timeout: 15), file: file, line: line)
    }

    /// Puts the tray's message away with a swipe down, as a person would
    /// when it covers what they want next: in UI tests a message stays until
    /// it's dismissed (`OpenlistTraysStay`).
    func dismissTray(file: StaticString = #filePath, line: UInt = #line) {
        guard let tray = trays.allElementsBoundByIndex.last(where: \.isHittable) else {
            return XCTFail("No tray message to put away", file: file, line: line)
        }
        let start = tray.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 80)))
        XCTAssertTrue(trays.firstMatch.waitForNonExistence(timeout: 5), "The tray's message is still up", file: file, line: line)
    }
}
