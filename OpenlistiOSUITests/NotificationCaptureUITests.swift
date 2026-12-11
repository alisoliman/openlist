//
//  NotificationCaptureUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// PhoneNotify on the simulator, through the system's own notification: a
/// review session posts the fixture's reminder or deadline notice as the
/// app words it (`OpenlistReviewNotify`), the banner is held to show its
/// buttons, and Tomorrow moves the task. Skipped unless `OPENLIST_CAPTURE=1`
/// is in the runner's environment, as the gallery is: it allows
/// notifications through SpringBoard's prompt and drives its banners.
/// `OPENLIST_CAPTURE_DIR` keeps each screenshot; `OPENLIST_CAPTURE_APPEARANCE`
/// sets the system's appearance and the app's, `OPENLIST_CAPTURE_CONTENT_SIZE`
/// the app's text size.
@MainActor
final class NotificationCaptureUITests: XCTestCase {
    private var runner: [String: String] { ProcessInfo.processInfo.environment }
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        try XCTSkipUnless(runner["OPENLIST_CAPTURE"] == "1", "Notification capture runs only when asked to capture")
        continueAfterFailure = false
        if let appearance = runner["OPENLIST_CAPTURE_APPEARANCE"], !appearance.isEmpty {
            XCUIDevice.shared.appearance = appearance == "dark" ? .dark : .light
        }
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
        super.tearDown()
    }

    /// A reminder held: Done, In 1 hour, This evening, Tomorrow; Tomorrow
    /// then plans the task for tomorrow, and Today says so.
    func testHeldReminderOffersDoneAndTheSnoozes() {
        let app = launch(notifying: "Order new water filters")
        let banner = notification(containing: "Order new water filters")
        keep("notify-banner")
        banner.press(forDuration: 1.2)
        let tomorrow = springboard.buttons["Tomorrow"]
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 10), "Held, the reminder offers Tomorrow")
        for title in ["Done", "In 1 hour", "This evening"] {
            XCTAssertTrue(springboard.buttons[title].exists, "Held, the reminder offers \(title)")
        }
        Thread.sleep(forTimeInterval: 1)
        keep("notify-held")
        tomorrow.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        Thread.sleep(forTimeInterval: 2)
        keep("notify-after-tomorrow")
    }

    /// A deadline's morning notice: "Due …: Book the ryokan" over its list
    /// and the day it's planned for.
    func testDeadlineNotice() {
        _ = launch(notifying: "deadline:Book the ryokan")
        _ = notification(containing: "Book the ryokan")
        keep("notify-deadline")
    }

    /// The app in a fresh review session that posts `spec`'s notification,
    /// with notifications allowed at SpringBoard's prompt.
    private func launch(notifying spec: String) -> XCUIApplication {
        let app = XCUIApplication.reviewSession(now: nil, environment: ["OpenlistReviewNotify": spec])
        if let appearance = runner["OPENLIST_CAPTURE_APPEARANCE"], !appearance.isEmpty {
            app.launchArguments += ["-settings.appearance", appearance]
        }
        // The app's text size; the notification keeps the system's.
        if let size = runner["OPENLIST_CAPTURE_CONTENT_SIZE"], !size.isEmpty {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        }
        app.launch()
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 20) { allow.tap() }
        return app
    }

    /// The banner whose words include `text`, once it has come in.
    private func notification(containing text: String) -> XCUIElement {
        let banner = springboard.otherElements.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 20), "The notification for \(text) arrives")
        return banner
    }

    private func keep(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = runner["OPENLIST_CAPTURE_DIR"], !folder.isEmpty {
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: url)
        }
    }
}
