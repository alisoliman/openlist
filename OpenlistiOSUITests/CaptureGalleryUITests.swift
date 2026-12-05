//
//  CaptureGalleryUITests.swift
//  OpenlistiOSUITests
//

import XCTest

/// A screenshot of every screen for design review, which
/// `Tools/capture-screens.sh` takes in each appearance and on each device.
/// Skipped unless `OPENLIST_CAPTURE=1` is in the runner's environment
/// (`TEST_RUNNER_OPENLIST_CAPTURE` through xcodebuild), so the suite's runs
/// pass over it.
///
/// Each test opens one state in a fresh review session on the mockups'
/// fixture and clock and attaches it as `NN-name`, from the test's own name
/// (`test07_triage_inbox` is `07-triage-inbox`), so a state that can't be
/// reached fails alone, with its reason, and the rest still run. Screens are
/// reached by launch route and accessibility identifier, never by where
/// something is drawn, so restyling a screen doesn't break its capture.
/// The script sets the simulator's appearance, contrast and text size; the
/// runner's `OPENLIST_CAPTURE_ORIENTATION` (`landscape` or `portrait`) turns
/// an iPad, `OPENLIST_CAPTURE_CONTENT_SIZE` (a `UIContentSizeCategory` name)
/// also pins the app's text size, and `OPENLIST_CAPTURE_DIR` saves each
/// screenshot there as it's taken, so a run cut short keeps what it has.
@MainActor
final class CaptureGalleryUITests: XCTestCase {
    private var runner: [String: String] { ProcessInfo.processInfo.environment }

    override func setUpWithError() throws {
        try XCTSkipUnless(runner["OPENLIST_CAPTURE"] == "1", "Screen capture runs only from Tools/capture-screens.sh")
        continueAfterFailure = false
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = runner["OPENLIST_CAPTURE_ORIENTATION"] == "portrait" ? .portrait : .landscapeLeft
        }
    }

    /// What the screen showed when a state couldn't be reached, for the
    /// run's failures.
    override func tearDown() {
        if let run = testRun, run.totalFailureCount > 0 {
            keep(XCUIScreen.main.screenshot(), as: "failed-\(shotName)")
        }
        super.tearDown()
    }

    // MARK: Today

    func test01_today() {
        let app = open(nil, screen: "screen.today")
        snap(app)
    }

    /// A tick, with Undo in the tray while it dwells.
    func test02_today_undo_tray() {
        let app = open(nil, screen: "screen.today")
        let tick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Complete '")).firstMatch
        require(tick.waitForExistence(timeout: 10), "Today has no open task to tick")
        tick.tap()
        require(app.buttons["tray.action"].waitForExistence(timeout: 5), "Ticking a task showed no tray with Undo")
        snap(app, settle: 0.6)
    }

    /// Everything done, Working's task first.
    func test03_today_clear() {
        let app = open("working", screen: "screen.working")
        app.buttons["working.done"].tap()
        app.waitForScreenToClose("screen.working")
        expect(app.screen("screen.today"), "Today after Working")
        let unticked = NSPredicate(format: "label BEGINSWITH 'Complete '")
        var ticked = 0
        // Ticks whichever open task can be tapped: the last tick's message
        // stays up in UI tests and can cover the next row, low on Today
        // under its ring and Now card, and a row leaving has no frame.
        var tries = 0
        while app.buttons.matching(unticked).count > 0, ticked < 25, tries < 50 {
            tries += 1
            let rows = app.buttons.matching(unticked).allElementsBoundByIndex.filter {
                $0.exists && $0.frame.width > 1 && $0.frame.height > 1
            }
            guard let first = rows.first else {
                usleep(300_000)
                continue
            }
            // On the page and not under the tray, else the page scrolls to it.
            // A row under the tray still reads as hittable, and a tap there
            // lands on its Undo, so the tray's frame is checked as well.
            let trays = app.otherElements.matching(identifier: "tray").allElementsBoundByIndex.filter(\.isHittable)
            if let next = rows.first(where: { row in
                app.frame.contains(row.frame) && row.isHittable
                    && !trays.contains { $0.frame.intersects(row.frame) }
            }) {
                next.tap()
                ticked += 1
            } else if !trays.isEmpty {
                app.dismissTray()
            } else if first.frame.minY < app.frame.midY {
                app.swipeDown()
            } else {
                app.swipeUp()
            }
        }
        require(app.buttons.matching(unticked).count == 0, "Today still has open tasks after \(ticked) ticks")
        // Each tick dwells before its row goes.
        _ = app.staticTexts["Today is clear"].waitForExistence(timeout: 15)
        // The last tick's Undo would cover the page.
        if app.otherElements.matching(identifier: "tray").allElementsBoundByIndex.contains(where: \.isHittable) {
            app.dismissTray()
        }
        snap(app, settle: 2)
    }

    func test04_timeline() {
        snap(open("timeline", screen: "screen.timeline"))
    }

    func test05_activity() {
        snap(open("activity", screen: "screen.activity"))
    }

    func test06_work() {
        snap(open("work", screen: "screen.work"))
    }

    func test07_working() {
        snap(open("working", screen: "screen.working"))
    }

    // MARK: Inbox and Capture

    func test08_inbox() {
        snap(open("inbox", screen: "screen.inbox"))
    }

    func test09_triage_inbox() {
        snap(open("triage", screen: "screen.triage"))
    }

    func test10_triage_no_date() {
        snap(open("triage:undated", screen: "screen.triage"))
    }

    func test11_capture_empty() {
        let app = open("capture", screen: "screen.capture")
        _ = app.waitForKeyboardToShow(timeout: 5)
        snap(app)
    }

    /// A typed task, its date, time, estimate and label read as tokens.
    func test12_capture_typed() {
        let app = open("capture", environment: ["OpenlistCaptureText": "Buy yen for the trip fri 6pm ~15m #travel"],
                       screen: "screen.capture")
        let field = app.textViews["capture.field"]
        require(field.waitForExistence(timeout: 5), "Capture has no field")
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH 'Buy yen'"), object: field)
        require(XCTWaiter().wait(for: [typed], timeout: 10) == .completed, "Capture's field never held the typed task")
        _ = app.waitForKeyboardToShow(timeout: 5)
        snap(app)
    }

    // MARK: Lists

    func test13_lists_cards() {
        let app = open("lists", screen: "screen.lists")
        let cards = app.buttons["lists.view.cards"]
        if cards.exists, !cards.isSelected { cards.tap() }
        snap(app)
    }

    func test14_lists_tasks() {
        let app = open("lists", screen: "screen.lists")
        let tasks = app.buttons["lists.view.tasks"]
        require(tasks.waitForExistence(timeout: 5), "Lists has no Tasks view switch")
        tasks.tap()
        require(tasks.wait(for: \.isSelected, toEqual: true, timeout: 5), "Lists didn't switch to its Tasks view")
        snap(app)
    }

    func test15_list_page() {
        snap(open("list:Weekend in Kyoto", screen: "screen.list"))
    }

    func test16_list_appearance() {
        let app = open("list:Weekend in Kyoto", screen: "screen.list")
        let tile = app.buttons["list.icon"]
        require(tile.waitForExistence(timeout: 5), "The list page has no icon tile")
        tile.tap()
        let sheet = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'appearance.'")).firstMatch
        expect(sheet, "the Icon & colour sheet")
        snap(app)
    }

    func test17_select_mode() {
        let app = open("list:Weekend in Kyoto", screen: "screen.list")
        let select = app.buttons["list.select"]
        for _ in 0..<4 where !(select.exists && select.isHittable) { app.swipeDown() }
        require(select.exists, "The list page has no Select button")
        select.tap()
        expect(app.screen("screen.select"), "Select mode")
        let rows = app.descendants(matching: .any).matching(identifier: "select.row")
        var picked = 0
        for index in 0..<rows.count where picked < 3 {
            let row = rows.element(boundBy: index)
            guard row.isHittable else { continue }
            row.tap()
            picked += 1
        }
        snap(app)
    }

    // MARK: Tasks

    func test18_task_detail() {
        snap(open("task:Write interview feedback for Priya", screen: "screen.taskDetail"))
    }

    func test19_task_history() {
        let app = open("task:Write interview feedback for Priya", screen: "screen.taskDetail")
        let history = app.buttons["detail.history"]
        // Clear of Trash and Start working, which stand over the page's
        // foot; swiped on the page, which on iPad is the task's column.
        let page = app.screen("screen.taskDetail")
        let trash = app.buttons["detail.trash"]
        for _ in 0..<6 where !(history.exists && history.isHittable && history.frame.maxY <= trash.frame.minY) {
            page.swipeUp()
        }
        require(history.exists, "Task detail has no History button")
        history.tap()
        expect(app.screen("screen.taskHistory"), "the task's History")
        snap(app)
    }

    func test20_find() {
        snap(open("find:#travel", screen: "screen.find"))
    }

    // MARK: Settings

    func test21_settings() {
        snap(open("settings", screen: "screen.settings"))
    }

    func test22_trash() {
        snap(open("trash", screen: "screen.trash"))
    }

    // MARK: Triage states

    /// A pass through the Inbox, one of each decision, finished: the ring
    /// and what each decision took.
    func test23_triage_finished() {
        let app = open("triage", screen: "screen.triage")
        let position = app.staticTexts["triage.position"]
        func card(_ index: Int) {
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "\(index) of 6"), object: position)
            require(XCTWaiter().wait(for: [shown], timeout: 10) == .completed, "Triage never dealt card \(index)")
            // Each card is dealt at the top of the page, where the last
            // decision's Undo can sit over its choices at the largest text
            // sizes: put it away, as a person would, before choosing.
            if app.otherElements.matching(identifier: "tray").allElementsBoundByIndex.contains(where: \.isHittable) {
                app.dismissTray()
            }
        }
        card(1)
        app.buttons["triage.later"].tap()
        card(2)
        app.buttons["Tomorrow"].tap()
        app.buttons["triage.next"].tap()
        card(3)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Home'")).firstMatch.tap()
        app.buttons["triage.next"].tap()
        card(4)
        app.buttons["triage.done"].tap()
        card(5)
        app.buttons["triage.delete"].tap()
        card(6)
        app.buttons["triage.snooze"].tap()
        let tomorrow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tomorrow'")).firstMatch
        require(tomorrow.waitForExistence(timeout: 5), "Snooze offered no Tomorrow")
        tomorrow.tap()
        require(app.staticTexts["Inbox triaged"].waitForExistence(timeout: 10), "Triage didn't finish")
        if app.otherElements.matching(identifier: "tray").allElementsBoundByIndex.contains(where: \.isHittable) {
            app.dismissTray()
        }
        snap(app, settle: 1.5)
    }

    /// A list picked on the card: the card takes the list's colour.
    func test24_triage_picked() {
        let app = open("triage", screen: "screen.triage")
        let home = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Home'")).firstMatch
        require(home.waitForExistence(timeout: 10), "Move to has no Home")
        home.tap()
        require(app.buttons["triage.next"].waitForExistence(timeout: 5), "Picking a list didn't offer Next")
        snap(app)
    }

    // MARK: Find, more states

    /// Words typed: the list whose name holds them, then the tasks, the
    /// words lit in each title.
    func test25_find_words() {
        let app = open("find:plan", screen: "screen.find")
        expect(app.screen("find.lists"), "Find's Lists group")
        snap(app)
    }

    /// Nothing typed yet: the labels and lists to start from.
    func test26_find_start() {
        let app = open("find:", screen: "screen.find")
        expect(app.screen("find.start"), "Find's labels and lists")
        snap(app)
    }

    /// Another list's poster in its own colour, with a high-priority task's
    /// marks in its rows.
    func test27_list_priority() {
        snap(open("list:Q3 planning", screen: "screen.list"))
    }

    // MARK: Shell

    /// The library that won't open: its failure screen with Try again.
    func test28_library_failure() {
        snap(open(nil, environment: ["OpenlistLibraryFailure": "The library file couldn’t be read."],
                  screen: "screen.libraryFailure"))
    }

    // MARK: Session D

    /// A task's History once it has a change on its timeline: starred on its
    /// page first, then History from the ⋯ menu.
    func test29_task_history_changes() {
        let app = open("task:Write interview feedback for Priya", screen: "screen.taskDetail")
        let star = app.buttons["detail.star"]
        expect(star, "Task detail's star")
        star.tap()
        let more = app.buttons["detail.more"]
        expect(more, "Task detail's ⋯ menu")
        more.tap()
        let history = app.buttons["Task history"]
        expect(history, "the ⋯ menu's Task history")
        history.tap()
        expect(app.screen("screen.taskHistory"), "the task's History")
        snap(app)
    }

    // MARK: Session E

    /// The component gallery's controls: the Off/On pill's one picked look,
    /// and the pill set and locked, as Task detail's Plan for today is for a
    /// task due today.
    func test30_gallery_controls() {
        snap(open(nil, environment: ["OpenlistComponentGallery": "1", "OpenlistGalleryPage": "1"],
                  screen: "screen.gallery"))
    }

    // MARK: Session D, round 4

    /// Task detail scrolled to its end: History, its last card, clear of
    /// Trash and Start working at every text size, on the iPhone and in the
    /// iPad's task column.
    func test31_task_detail_end() {
        let app = open("task:Write interview feedback for Priya", screen: "screen.taskDetail")
        let page = app.screen("screen.taskDetail")
        let history = app.buttons["detail.history"]
        for _ in 0..<6 {
            page.swipeUp()
            if history.exists, history.isHittable { break }
        }
        // Once more, to the end of the scroll, and let it come to rest.
        page.swipeUp()
        expect(history, "Task detail's History")
        snap(app, settle: 1.5)
    }

    /// A fuller task's page: high priority (the flag the rows draw, and
    /// "High"), a note, a label, planned for today and being worked on.
    func test32_task_detail_priority() {
        snap(open("task:Draft Q3 OKRs", screen: "screen.taskDetail"))
    }

    // MARK: Session C

    /// Lists' cards scrolled to their end: the last card, New list and
    /// the folds come to rest clear of the dock, at every text size.
    func test33_lists_end() {
        let app = open("lists", screen: "screen.lists")
        let cards = app.buttons["lists.view.cards"]
        if cards.exists, !cards.isSelected { cards.tap() }
        scrollToEnd(app)
        snap(app)
    }

    /// A list's page scrolled to its end: "1 done" clear of the dock.
    func test34_list_page_end() {
        let app = open("list:Weekend in Kyoto", screen: "screen.list")
        scrollToEnd(app)
        snap(app)
    }

    /// Find's results scrolled to their end, the last row clear of the dock.
    func test35_find_end() {
        let app = open("find:#travel", screen: "screen.find")
        scrollToEnd(app)
        snap(app)
    }

    // MARK: Session D

    /// The fuller task's page (32's) scrolled to its end: History at rest
    /// clear of "Open timer" and Trash, at every text size.
    func test36_task_detail_priority_end() {
        let app = open("task:Draft Q3 OKRs", screen: "screen.taskDetail")
        let page = app.screen("screen.taskDetail")
        for _ in 0..<6 { page.swipeUp() }
        expect(app.buttons["detail.history"], "Task detail's History")
        snap(app, settle: 1.5)
    }

    // MARK: Helpers

    /// Swipes up past the end of any of the fixture's pages, at any text size.
    private func scrollToEnd(_ app: XCUIApplication) {
        for _ in 0..<6 { app.swipeUp() }
    }

    /// `test07_triage_inbox` → `07-triage-inbox`.
    private var shotName: String {
        // XCTest names a test "-[CaptureGalleryUITests test07_triage_inbox]".
        let method = name.split(separator: " ").last.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "]")) } ?? name
        return String(method.dropFirst("test".count)).replacingOccurrences(of: "_", with: "-")
    }

    /// The app in a fresh review session, opened on `route`, once `screen` is up.
    private func open(_ route: String?, environment: [String: String] = [:], screen: String) -> XCUIApplication {
        var variables = environment
        if let route { variables["OpenlistOpenRoute"] = route }
        let app = XCUIApplication.reviewSession(environment: variables)
        if let size = runner["OPENLIST_CAPTURE_CONTENT_SIZE"], !size.isEmpty {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        }
        app.launch()
        // The first launch after the simulator boots can be slow.
        expect(app.screen(screen), screen, timeout: 45)
        return app
    }

    private func expect(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 10) {
        require(element.waitForExistence(timeout: timeout), "\(what) did not appear")
    }

    private func require(_ condition: Bool, _ reason: String) {
        if !condition { XCTFail("Couldn't capture \(shotName): \(reason)") }
    }

    /// The whole screen, status bar included, once springs and the tray settle.
    private func snap(_ app: XCUIApplication, settle: TimeInterval = 1) {
        Thread.sleep(forTimeInterval: settle)
        keep(XCUIScreen.main.screenshot(), as: shotName)
    }

    private func keep(_ shot: XCUIScreenshot, as name: String) {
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
