//
//  WidgetsUITests.swift
//  OpenlistiOSUITests
//

import XCTest
import Vision

/// The widgets (`Widgets` artboard), outside the app: the Focus Live
/// Activity in the Dynamic Island and on the Lock Screen (Notification
/// Center draws it), the Home Screen gallery's six widgets with the
/// artboard's day, the Lock Screen's Today and Up next, and the Say tasks
/// control in Control Center's gallery. SpringBoard is driven by what it
/// shows, so each step is saved for review (`OPENLIST_SHOTS_DIR`, as
/// `ScreensUITests`).
final class WidgetsUITests: XCTestCase {
    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }
    @MainActor private var posterboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.PosterBoard") }

    override func setUp() {
        continueAfterFailure = true
    }

    /// The build is unsigned, as the checks make it (`Tools/run-ios-checks.sh`
    /// sets `OPENLIST_UNSIGNED_WIDGETS=1`): siriactionsd refuses the widget
    /// extension, so none of its App Intents resolves. A signed run leaves it
    /// unset, and checks the control and the List in full.
    private var unsignedWidgets: Bool { ProcessInfo.processInfo.environment["OPENLIST_UNSIGNED_WIDGETS"] == "1" }

    /// Focus on a shared pomodoro, as the fixture has Draft Q3 OKRs under
    /// way (`PhoneLive`, `PhoneIsland`): the island's ring, which VoiceOver
    /// reads as Focus and its round, and timer, held open to "Focus · round 1
    /// of 4" over the task with Pause and Done; the Lock Screen card with
    /// "Focus", its round dots, the task, Pause and Done; Pause and Resume
    /// from the card act in the app and the card follows, Pause turning to
    /// Resume and "Focus" to "Paused"; the card opens Focus, whose Skip to
    /// break turns it to "Break" with Resume, which ends the break from the
    /// card; Done ends it. On the system clock, as the activity's buttons
    /// stamp their taps: a pinned clock would find them from days ahead.
    @MainActor
    func testFocusLiveActivity() throws {
        let app = XCUIApplication.reviewSession(now: nil)
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        sleep(2)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
        sleep(2)
        snap("island-compact")
        // The compact ring tells VoiceOver the round, as the minimal island's does.
        let ring = springboard.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Focus · round'")).firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 5), "The compact island's ring reads as Focus and its round")

        // Held, the island opens to the expanded presentation.
        expandIsland()
        snap("island-expanded")
        XCTAssertTrue(springboard.buttons["Pause"].waitForExistence(timeout: 3), "The expanded island has Pause")
        XCTAssertTrue(springboard.buttons["Done"].exists, "The expanded island has Done")
        try assertRenderedText(["Draft Q3 OKRs", "Pause", "Done"],
                               anyOf: ["round 1 of 4", "round 2 of 4", "round 3 of 4", "round 4 of 4"])
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        sleep(1)

        // Notification Center draws the Lock Screen presentation.
        openNotificationCenter()
        snap("lock-live-activity")
        // The first activity asks once whether Openlist may show them; the
        // card moves down as the question goes, so let it settle.
        // Later, the system asks again whether to keep allowing them.
        let allow = springboard.buttons["Allow"].exists ? springboard.buttons["Allow"] : springboard.buttons["Always Allow"]
        if allow.waitForExistence(timeout: 2) {
            allow.tap()
            sleep(3)
        }
        let pause = springboard.buttons["Pause"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 5), "The Lock Screen card has Pause")
        XCTAssertTrue(springboard.buttons["Done"].exists, "The Lock Screen card has Done")
        try assertRenderedText(["Focus", "Draft Q3 OKRs", "Pause", "Done"])
        // Pause from the card acts in the app, and the card follows: Pause
        // turns to Resume, "Focus" to "Paused", and the timer holds. The system can take a while
        // to run the first intent on a loaded machine (19 s was seen on CI),
        // so each step waits up to a minute.
        pause.tap()
        XCTAssertTrue(springboard.buttons["Resume"].waitForExistence(timeout: 60), "Pause from the card pauses the work")
        try assertRenderedText(["Paused", "Resume"])
        snap("lock-live-activity-paused")
        springboard.buttons["Resume"].firstMatch.tap()
        XCTAssertTrue(springboard.buttons["Pause"].waitForExistence(timeout: 60), "Resume from the card resumes it")

        // The card opens Focus (a tap on its task, above the buttons), where
        // Skip to break starts the round's break; the card follows.
        let card = springboard.buttons["Pause"].firstMatch.frame
        springboard.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: card.minX + 60, dy: card.minY - 44)).tap()
        app.waitForScreen("screen.working", timeout: 20)
        app.buttons["focus.skip"].tap()
        sleep(1)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
        openNotificationCenter()
        let resume = springboard.buttons["End the break and resume"].firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 60), "On a break the card offers Resume, which ends it")
        try assertRenderedText(["Break", "Resume", "Done"])
        snap("lock-live-activity-break")
        resume.tap()
        XCTAssertTrue(springboard.buttons["Pause"].waitForExistence(timeout: 60), "Resume on a break ends it from the card")
        closeNotificationCenter()

        // Done, from the expanded island, completes the task in the app,
        // and the activity goes.
        expandIsland()
        let done = springboard.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        let ended = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                              object: springboard.buttons["Pause"])
        XCTAssertEqual(XCTWaiter().wait(for: [ended], timeout: 60), .completed, "Done from the island ends it")
        snap("island-done")
    }

    /// The Home Screen gallery's Openlist widgets, each with its name and
    /// words and the artboard's day drawn in it: Today with what's done
    /// ("5 done today"), Up next with what's next and never that, Quick add
    /// with "3 to file", Activity's
    /// "6-day streak", the List's Side projects and the Agenda's "No time
    /// yet". Every page is walked, so each kind's sizes are seen.
    @MainActor
    func testWidgetGallery() throws {
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
        sleep(1)
        // An empty spot on the Home Screen: a long press starts editing.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 1.6)
        sleep(1)
        snap("home-editing")
        let edit = springboard.buttons["Edit"]
        if edit.waitForExistence(timeout: 3) {
            edit.tap()
            sleep(1)
            let add = springboard.buttons["Add Widget"].exists ? springboard.buttons["Add Widget"] : springboard.buttons["Add Widgets"]
            if add.waitForExistence(timeout: 3) { add.tap() }
        } else if springboard.buttons["Add Widget"].exists {
            springboard.buttons["Add Widget"].tap()
        }
        sleep(2)
        snap("gallery")
        let search = springboard.searchFields.firstMatch
        guard search.waitForExistence(timeout: 5) else {
            XCTFail("The Home Screen widget gallery did not open. \(springboard.debugDescription)")
            return
        }
        search.tap()
        search.typeText("Openlist")
        sleep(2)
        snap("gallery-search")
        try requireNamedElement("Openlist", in: [springboard]).tap()
        // Previews draw a moment after each page settles.
        sleep(4)
        try requireNamedElement("Add Widget", in: [springboard])

        // The artboard's day, which the gallery draws around the real clock:
        // what's next moves through the day, the open tasks don't.
        let day = ["Workshop proposal", "Book Vienna flights", "Reply to Robin", "Pair motion sensor", "Pack for Vienna"]
        // Today's large size says what's done ("5 done today"), which Up
        // next never draws, so neither can pass for the other.
        let kinds: [GalleryKind] = [
            GalleryKind(name: "Today", words: "Your day’s ring and what’s next. Tick tasks off without opening the app.",
                        drawn: ["done today"]),
            GalleryKind(name: "Up next", words: "What’s next today, with ▶ to start focus, and the day’s tasks to tick.",
                        drawn: day, unlike: ["done today"]),
            GalleryKind(name: "Quick capture", words: "Add a task, or say it. Shows what’s waiting in Inbox.",
                        drawn: ["3 to file", "Send Jun the photos"]),
            GalleryKind(name: "Activity", words: "What you’ve finished, day by day, and your streak.", drawn: ["6-day streak"]),
            GalleryKind(name: "List", words: "A list you pick: its ring and its tasks to tick.", drawn: ["Side projects"],
                        configured: true),
            GalleryKind(name: "Agenda", words: "Today’s schedule, untimed tasks and a shortcut to this week.",
                        drawn: ["No time yet"]),
        ]
        // On an unsigned build a configured kind stays empty, as the checks
        // below say: its pages get one look each, and the walk ends without it.
        let drawable = kinds.filter { !($0.configured && unsignedWidgets) }.map(\.name)
        var seen: Set<String> = []
        var drawn: Set<String> = []
        // A page is what it reads: a swipe that changes nothing has reached
        // the last (the dots' value doesn't follow the pages).
        var lastPage = ""
        for page in 1...24 {
            // The page on show, not one peeking in from beside it.
            let screen = springboard.frame
            let shown = kinds.filter { kind in
                let words = springboard.staticTexts[kind.words].firstMatch
                return words.exists && screen.contains(CGPoint(x: words.frame.midX, y: words.frame.midY))
            }
            for kind in shown {
                seen.insert(kind.name)
                guard !drawn.contains(kind.name),
                      try renderedText(matchesAnyOf: kind.drawn, timeout: drawable.contains(kind.name) ? 4 : 0) else { continue }
                let other = try kind.unlike.isEmpty ? false : renderedText(matchesAnyOf: kind.unlike, timeout: 0)
                if !other { drawn.insert(kind.name) }
            }
            snap("gallery-openlist-\(page)")
            let read = try recognizedText()
            if seen.count == kinds.count && drawn.isSuperset(of: drawable) || read == lastPage { break }
            lastPage = read
            springboard.swipeLeft()
            sleep(3)
        }
        for kind in kinds {
            XCTAssertTrue(seen.contains(kind.name), "The gallery offers \(kind.name), with its words")
            if kind.configured, unsignedWidgets {
                // A configurable widget's preview goes through its App
                // Intent, which the system won't resolve for an unsigned
                // build: it may stay empty here, and draws signed.
                XCTExpectFailure("\(kind.name)'s intent doesn't resolve on an unsigned build", options: .nonStrict()) {
                    XCTAssertTrue(drawn.contains(kind.name), "\(kind.name) draws the artboard's day: one of \(kind.drawn)")
                }
            } else {
                XCTAssertTrue(drawn.contains(kind.name), "\(kind.name) draws the artboard's day: one of \(kind.drawn)")
            }
        }
    }

    /// The Lock Screen's Openlist widgets, from the Lock Screen's own
    /// gallery, reached from the cover sheet: Today's ring and Up next's
    /// "Next · 14:00" over the task.
    @MainActor
    func testLockScreenWidgetGallery() throws {
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
        sleep(1)
        openNotificationCenter()
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).press(forDuration: 1.6)
        sleep(2)
        snap("lock-customize")
        for title in ["Customize", "Lock Screen"] {
            let button = springboard.buttons[title]
            if button.waitForExistence(timeout: 3) {
                button.tap()
                sleep(2)
                snap("lock-customize-\(title.lowercased().replacingOccurrences(of: " ", with: "-"))")
            }
        }
        // PosterBoard exposes the visible ADD WIDGETS row by this identifier,
        // but its duplicate remote accessibility elements can report that
        // they are not hittable. Only use the observed row's center after
        // checking that its whole frame is on screen.
        let lockApps = [posterboard, springboard]
        let addWidgets = posterboard.buttons.matching(identifier: "grouped-widgets-reticle-view").firstMatch
        guard addWidgets.waitForExistence(timeout: 20) else {
            snap("lock-missing-add-widgets")
            XCTFail("The Lock Screen editor must expose its widget row. \(posterboard.debugDescription)")
            return
        }
        let widgetFrame = addWidgets.frame
        guard widgetFrame.width > 0, widgetFrame.height > 0,
              springboard.frame.contains(widgetFrame) else {
            snap("lock-add-widgets-offscreen")
            XCTFail("The widget row must be fully on screen before tapping: \(widgetFrame)")
            return
        }
        snap("lock-add-widgets-before-tap")
        if addWidgets.isHittable {
            addWidgets.tap()
        } else {
            addWidgets.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        sleep(2)
        snap("lock-gallery")
        var openlist = namedElement("Openlist", in: lockApps)
        for _ in 0..<4 where openlist == nil {
            posterboard.swipeUp()
            sleep(1)
            openlist = namedElement("Openlist", in: lockApps)
        }
        snap("lock-gallery-scrolled")
        try XCTUnwrap(openlist, "Openlist must be present in the Lock Screen widget gallery. \(posterboard.debugDescription)").tap()
        sleep(2)
        try requireNamedElement("Openlist", in: lockApps)
        snap("lock-gallery-openlist")
        // Today's ring has no words of its own: the page names it, with
        // the widget's words.
        try assertRenderedText(["Today", "Tick tasks off without"])
        // Then Up next: the time and "Next" over the task, whichever is next
        // on the artboard's day at this hour, or the day done.
        var found = false
        for _ in 0..<3 where !found {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.73))
                .press(forDuration: 0.05, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.73)))
            sleep(2)
            // A task of the canvas day, or its end, not just the gallery's
            // own "Up next" heading (whose "next" would match "Next").
            found = try renderedText(matchesAnyOf: ["Workshop proposal", "Book Vienna flights", "Reply to Robin",
                                                    "Ship Lantern notes", "Pair motion sensor", "Pack for Vienna",
                                                    "Nothing else planned"])
                && renderedText(matchesAnyOf: ["Up next"])
        }
        snap("lock-gallery-openlist-2")
        XCTAssertTrue(found, "Up next on the Lock Screen says what's next")
    }

    /// The Say tasks control in Control Center's gallery, under Openlist, by
    /// its name. Drawing a control resolves its intent, which the system
    /// won't do for the unsigned builds the checks make (siriactionsd
    /// refuses the extension), and WidgetKit traps: on such a build the
    /// extension's crash is expected, and only that.
    @MainActor
    func testSayTasksControl() throws {
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 10))
        sleep(1)
        // Control Center, from the top right, then its editing and gallery.
        let corner = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.002))
        corner.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.6)))
        sleep(2)
        snap("control-center")
        let addControl = springboard.buttons["Add a Control"]
        if !addControl.waitForExistence(timeout: 2) {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).press(forDuration: 1.6)
            sleep(2)
        }
        snap("control-center-editing")
        guard addControl.waitForExistence(timeout: 5) else {
            XCTFail("Control Center's editing must offer Add a Control. \(springboard.debugDescription)")
            return
        }
        // Only the gallery draws the control: the extension's crash there,
        // on an unsigned build, is expected, and nothing else. XCTest records
        // a crash from its own monitor, not from the step that caused it, so
        // a closure can't hold it: the expectation covers the test, and its
        // matcher takes that crash alone.
        if unsignedWidgets {
            let unsigned = XCTExpectedFailure.Options()
            unsigned.isStrict = false
            unsigned.issueMatcher = { $0.compactDescription.contains("Critical process OpenlistiOSWidget crashed") }
            XCTExpectFailure("An unsigned build's extension can't resolve the control's intent", options: unsigned)
        }
        addControl.tap()
        sleep(2)
        let search = springboard.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "The controls gallery has a search field")
        search.tap()
        search.typeText("Say tasks")
        sleep(2)
        snap("control-gallery-search")
        try requireNamedElement("Say tasks", in: [springboard])
        try assertRenderedText(["Say tasks"])
        snap("control-gallery-say-tasks")
        XCUIDevice.shared.press(.home)
        sleep(1)
        XCUIDevice.shared.press(.home)
    }

    private struct GalleryKind {
        var name: String
        /// Its description, which the gallery shows over its pages.
        var words: String
        /// Words of the artboard's day it draws, any one of them.
        var drawn: [String]
        /// Words that mean it's another kind's page.
        var unlike: [String] = []
        /// Configured through an App Intent (the List's list).
        var configured = false
    }

    @MainActor
    private func expandIsland() {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.028)).press(forDuration: 1.2)
        sleep(2)
    }

    @MainActor
    private func openNotificationCenter() {
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.002))
        top.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.75)))
        sleep(2)
    }

    @MainActor
    private func closeNotificationCenter() {
        let bottom = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.995))
        bottom.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
        sleep(1)
    }

    // MARK: Helpers

    @MainActor
    private func namedElement(_ label: String, in apps: [XCUIApplication]) -> XCUIElement? {
        // The Home Screen gallery prefixes Add Widget with a space.
        let labelPattern = "\\s*" + NSRegularExpression.escapedPattern(for: label) + "\\s*"
        for app in apps {
            let matches = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES[c] %@", labelPattern))
            if let element = matches.allElementsBoundByIndex.first(where: { $0.exists && $0.isHittable }) {
                return element
            }
        }
        return nil
    }

    @MainActor
    @discardableResult
    private func requireNamedElement(_ label: String, in apps: [XCUIApplication], timeout: TimeInterval = 10) throws -> XCUIElement {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let element = namedElement(label, in: apps) { return element }
            usleep(250_000)
        } while Date() < deadline
        snap("widget-missing-\(label.lowercased().replacingOccurrences(of: " ", with: "-"))")
        return try XCTUnwrap(nil as XCUIElement?, "Missing visible \(label). \(apps.map(\.debugDescription).joined(separator: "\n"))")
    }

    /// Whether the screen shows any of `words`, read from its pixels: what a
    /// widget draws isn't in SpringBoard's accessibility tree.
    @MainActor
    private func renderedText(matchesAnyOf words: [String], timeout: TimeInterval = 8) throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let recognized = try recognizedText()
            if words.contains(where: { (" " + recognized + " ").contains(" " + normalizeText($0) + " ") }) { return true }
            usleep(500_000)
        } while Date() < deadline
        return false
    }

    @MainActor
    private func recognizedText() throws -> String {
        let pixels = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage, "The screenshot must contain pixels")
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: pixels).perform([request])
        return normalizeText((request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " "))
    }

    @MainActor
    private func assertRenderedText(_ expected: [String], anyOf alternatives: [String] = [], timeout: TimeInterval = 20,
                                    file: StaticString = #filePath, line: UInt = #line) throws {
        let deadline = Date().addingTimeInterval(timeout)
        var recognized = ""
        repeat {
            let pixels = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage,
                                      "The widget screenshot must contain pixels", file: file, line: line)
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: pixels).perform([request])
            recognized = normalizeText((request.results ?? []).compactMap {
                $0.topCandidates(1).first?.string
            }.joined(separator: " "))
            func contains(_ text: String) -> Bool {
                (" " + recognized + " ").contains(" " + normalizeText(text) + " ")
            }
            if expected.allSatisfy(contains) && (alternatives.isEmpty || alternatives.contains(where: contains)) {
                return
            }
            usleep(500_000)
        } while Date() < deadline
        XCTFail("Expected rendered widget text \(expected), one of \(alternatives). Recognized: \(recognized)", file: file, line: line)
    }

    private func normalizeText(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "\\s*/\\s*", with: "/", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    @MainActor
    private func snap(_ name: String) {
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
