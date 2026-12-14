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
/// also pins the app's text size, `OPENLIST_CAPTURE_APPEARANCE` (`light`,
/// `dark`) and `OPENLIST_CAPTURE_REDUCE_MOTION=1` set the app's own
/// appearance and Reduce motion, and `OPENLIST_CAPTURE_DIR` saves each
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

    func test55_row_deadline() {
        let app = open(nil, screen: "screen.today")
        app.buttons["task.due.Reserve the Nishiki market tour"].tap()
        expect(app.buttons["dateSheet.day.0"], "The two weeks")
        snap(app, settle: 1)
    }

    /// A tick, dwelling on its row with the undo countdown (`PhoneComplete`).
    func test02_today_undo_tray() {
        let app = open(nil, screen: "screen.today")
        let tick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Complete '")).firstMatch
        require(tick.waitForExistence(timeout: 10), "Today has no open task to tick")
        tick.tap()
        require(app.buttons["row.undo"].waitForExistence(timeout: 5), "Ticking a task showed no countdown with Undo")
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
        // under its ring and Up next, and a row leaving has no frame.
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
        _ = app.staticTexts["All done"].waitForExistence(timeout: 15)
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

    func test06_calendar() {
        snap(open("calendar", screen: "screen.calendar"))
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
        snap(open("lists", screen: "screen.lists"))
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
        app.pickFromMenu("list.options", "Select tasks")
        expect(app.screen("select.bar"), "Select mode")
        for title in ["Renew passports", "Reserve the Nishiki market tour", "Pick up JR passes at Kyoto Station"] {
            let row = app.buttons[title]
            if row.exists, row.isHittable { row.tap() }
        }
        snap(app)
    }

    // MARK: Tasks

    func test18_task_detail() {
        snap(open("task:Write interview feedback for Priya", screen: "screen.taskDetail"))
    }

    func test19_task_history() {
        let app = open("task:Write interview feedback for Priya", screen: "screen.taskDetail")
        let more = app.buttons["detail.more"]
        expect(more, "Task detail's ⋯ menu")
        more.tap()
        let history = app.buttons["Task history"]
        expect(history, "the ⋯ menu's Task history")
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

    /// A pass through the Inbox filed: snoozed, filed as suggested, and
    /// the rest filed all at once, then Everything's filed.
    func test23_triage_finished() {
        let app = open("triage", screen: "screen.triage")
        let position = app.descendants(matching: .any)["triage.position"]
        func card(_ index: Int) {
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "\(index) of 6"), object: position)
            require(XCTWaiter().wait(for: [shown], timeout: 10) == .completed, "Filing never dealt card \(index)")
        }
        card(1)
        app.buttons["triage.snooze"].tap()
        card(2)
        app.buttons["triage.next"].tap()
        card(3)
        app.buttons["triage.fileAll"].tap()
        require(app.staticTexts["Everything’s filed"].waitForExistence(timeout: 15), "Filing didn't finish")
        if app.otherElements.matching(identifier: "tray").allElementsBoundByIndex.contains(where: \.isHittable) {
            app.dismissTray()
        }
        snap(app, settle: 1.5)
    }

    /// The card's list changed: the chip cross-fades to it.
    func test24_triage_picked() {
        let app = open("triage", screen: "screen.triage")
        let list = app.buttons["triage.list"]
        require(list.waitForExistence(timeout: 10), "The card has no list chip")
        list.tap()
        let home = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Home'")).firstMatch
        require(home.waitForExistence(timeout: 5), "The list picker has no Home")
        home.tap()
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

    /// A task's History once it has a change on its timeline: flagged from
    /// its page's + first, then History from the ⋯ menu.
    func test29_task_history_changes() {
        let app = open("task:Write interview feedback for Priya", screen: "screen.taskDetail")
        let add = app.buttons["detail.add"]
        expect(add, "Task detail's +")
        add.tap()
        app.buttons["Flag"].tap()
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

    /// Task detail scrolled to its end: Add a step, its last line, clear of
    /// Trash and ▶ at every text size, on the iPhone and in the iPad's task
    /// column.
    func test31_task_detail_end() {
        let app = open("task:Write interview feedback for Priya", screen: "screen.taskDetail")
        let page = app.screen("screen.taskDetail")
        for _ in 0..<6 { page.swipeUp() }
        expect(app.buttons["detail.addSubtaskStart"], "Task detail's Add a step")
        snap(app, settle: 1.5)
    }

    /// A fuller task's page: an older library's high priority, read as the
    /// flag, a note, a label, planned for today and being worked on.
    func test32_task_detail_priority() {
        snap(open("task:Draft Q3 OKRs", screen: "screen.taskDetail"))
    }

    // MARK: Session C

    /// Lists' cards scrolled to their end: the last card, New list and
    /// the folds come to rest clear of the dock, at every text size.
    func test33_lists_end() {
        let app = open("lists", screen: "screen.lists")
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

    /// The fuller task's page (32's) scrolled to its end: Add a step at rest
    /// clear of ▶ and Trash, at every text size.
    func test36_task_detail_priority_end() {
        let app = open("task:Draft Q3 OKRs", screen: "screen.taskDetail")
        let page = app.screen("screen.taskDetail")
        for _ in 0..<6 { page.swipeUp() }
        expect(app.buttons["detail.addSubtaskStart"], "Task detail's Add a step")
        snap(app, settle: 1.5)
    }

    // MARK: The date sheet's other places

    /// The task page's date in the date sheet (`PhoneSwipeDate`).
    func test37_date_sheet_task() {
        let app = open("task:Fix the dripping bathroom tap", screen: "screen.taskDetail")
        app.buttons["detail.when"].tap()
        expect(app.screen("dateSheet"), "The date sheet")
        // Keep the start of the grid in view when the days wrap.
        let first = app.buttons["dateSheet.day.0"]
        let sheet = app.screen("dateSheet")
        if first.frame.minY > app.windows.firstMatch.frame.height * 0.6 {
            sheet.swipeUp(velocity: .slow)
        }
        snap(app, settle: 1)
    }

    /// The task page's + Deadline: the date sheet with its Deadline row on.
    func test38_date_sheet_deadline() {
        let app = open("task:Fix the dripping bathroom tap", screen: "screen.taskDetail")
        app.pickFromMenu("detail.add", "Deadline")
        expect(app.buttons["dateSheet.deadline"], "The Deadline row")
        revealDeadline(in: app)
        snap(app, settle: 1)
    }

    /// The Deadline row on with today the deadline: today chosen in the
    /// ink, in light, dark and with Increase Contrast.
    func test47_deadline_today() {
        let app = open("task:Reserve the Nishiki market tour", screen: "screen.taskDetail")
        app.buttons["detail.deadline"].tap()
        expect(app.buttons["dateSheet.day.0"], "The two weeks")
        snap(app, settle: 1)
    }

    /// The Deadline row off with a deadline set: its day in red and ×, at
    /// every size (stacked at the accessibility sizes).
    func test48_deadline_set() {
        let app = open("task:Reserve the Nishiki market tour", screen: "screen.taskDetail")
        app.buttons["detail.when"].tap()
        expect(app.buttons["dateSheet.clearDeadline"], "The deadline's ×")
        revealDeadline(in: app)
        snap(app, settle: 1)
    }

    /// At the accessibility sizes the sheet scrolls: up until its Deadline
    /// row is in sight, whole.
    private func revealDeadline(in app: XCUIApplication) {
        let row = app.buttons["dateSheet.deadline"]
        let foot = app.windows.firstMatch.frame.maxY - 40
        for _ in 0..<6 where row.frame.maxY > foot { app.screen("dateSheet").swipeUp() }
    }

    /// Typing a deadline: the row stays on over the box, which asks for a
    /// deadline and says a time isn't one.
    func test49_deadline_typing() {
        let app = open("task:Fix the dripping bathroom tap", screen: "screen.taskDetail")
        app.pickFromMenu("detail.add", "Deadline")
        let field = app.textFields["dateSheet.field"]
        expect(field, "The box")
        field.tap()
        field.typeText("fri 3pm")
        expect(app.staticTexts["A deadline is a whole day: try “fri” or “14 dec”"], "What the box says")
        snap(app, settle: 1)
    }

    /// The morning card (`PhoneMorning`).
    func test39_morning_card() {
        let app = open("today", environment: ["OpenlistMorning": "1"], screen: "screen.today")
        expect(app.buttons["morning.oneByOne"], "The morning card")
        snap(app, settle: 1)
    }

    /// One by one: the first leftover in the date sheet, "1 of 3".
    func test40_morning_walk() {
        let app = open("today", environment: ["OpenlistMorning": "1"], screen: "screen.today")
        expect(app.buttons["morning.oneByOne"], "The morning card")
        app.buttons["morning.oneByOne"].tap()
        expect(app.staticTexts["dateSheet.step"], "The walk's first step")
        snap(app, settle: 1)
    }

    /// Filing's day in the date sheet (`PhoneInbox`'s "Tap to change").
    func test41_filing_date_sheet() {
        let app = open("triage", screen: "screen.triage")
        app.buttons["triage.day"].tap()
        expect(app.screen("dateSheet"), "The date sheet")
        snap(app, settle: 1)
    }

    /// A repeating task's day picked: `PhoneRepeatMove`'s question in the
    /// date sheet's place.
    func test42_repeat_question_in_date_sheet() {
        let app = open("today", screen: "screen.today")
        let row = app.screen("task.swipe.Ask Mika to water the planters")
        expect(row, "The planters' row")
        for _ in 0..<14 where !row.isHittable { app.swipeUp() }
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        expect(app.buttons["dateSheet.tomorrow"], "The date sheet")
        app.buttons["dateSheet.tomorrow"].tap()
        expect(app.buttons["repeatMove.once"], "The repeat question")
        snap(app, settle: 1)
    }

    /// Motion, for the screen recording the run keeps: the task page's date
    /// set from the sheet (press, tick, close, the chip rolling), its
    /// deadline with its row on and off, Filing's day cross-fading, and the
    /// morning card leaving as its titles move into Today. Each ends on a
    /// screenshot of where it landed.
    func test43_motion_date_sheet() {
        let app = open("task:Fix the dripping bathroom tap", screen: "screen.taskDetail")
        Thread.sleep(forTimeInterval: 1)
        app.buttons["detail.when"].tap()
        expect(app.buttons["dateSheet.tomorrow"], "The date sheet")
        Thread.sleep(forTimeInterval: 1.2)
        app.buttons["dateSheet.tomorrow"].tap()
        Thread.sleep(forTimeInterval: 2)
        // The Deadline row on and off (the mode switch), then on, and a day.
        app.buttons["detail.when"].tap()
        let row = app.buttons["dateSheet.deadline"]
        expect(row, "The date sheet")
        Thread.sleep(forTimeInterval: 1)
        row.tap()
        Thread.sleep(forTimeInterval: 1.2)
        row.tap()
        Thread.sleep(forTimeInterval: 1.2)
        row.tap()
        Thread.sleep(forTimeInterval: 1)
        app.buttons["dateSheet.day.7"].tap()
        Thread.sleep(forTimeInterval: 2)
        snap(app, settle: 0.5)
    }

    func test44_motion_filing_day() {
        let app = open("triage", screen: "screen.triage")
        Thread.sleep(forTimeInterval: 1)
        app.buttons["triage.day"].tap()
        expect(app.buttons["dateSheet.tonight"], "The date sheet")
        Thread.sleep(forTimeInterval: 1.2)
        app.buttons["dateSheet.tonight"].tap()
        Thread.sleep(forTimeInterval: 2)
        snap(app, settle: 0.5)
    }

    func test45_motion_morning() {
        let app = open("today", environment: ["OpenlistMorning": "1"], screen: "screen.today")
        expect(app.buttons["morning.moveAll"], "The morning card")
        Thread.sleep(forTimeInterval: 1.5)
        app.buttons["morning.moveAll"].tap()
        Thread.sleep(forTimeInterval: 2.5)
        snap(app, settle: 0.5)
    }

    func test46_motion_morning_walk_and_repeat() {
        let app = open("today", environment: ["OpenlistMorning": "1"], screen: "screen.today")
        expect(app.buttons["morning.oneByOne"], "The morning card")
        Thread.sleep(forTimeInterval: 1.2)
        app.buttons["morning.oneByOne"].tap()
        for tile in ["today", "tomorrow", "today"] {
            expect(app.buttons["dateSheet.\(tile)"], "A step of the walk")
            Thread.sleep(forTimeInterval: 1.2)
            app.buttons["dateSheet.\(tile)"].tap()
        }
        Thread.sleep(forTimeInterval: 1.5)
        let row = app.screen("task.swipe.Ask Mika to water the planters")
        expect(row, "The planters' row")
        for _ in 0..<14 where !row.isHittable { app.swipeUp() }
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        expect(app.buttons["dateSheet.tomorrow"], "The date sheet")
        Thread.sleep(forTimeInterval: 1)
        app.buttons["dateSheet.tomorrow"].tap()
        expect(app.buttons["repeatMove.once"], "The repeat question")
        Thread.sleep(forTimeInterval: 1.2)
        app.buttons["repeatMove.once"].tap()
        Thread.sleep(forTimeInterval: 2)
        snap(app, settle: 0.5)
    }

    // MARK: Firsts and ends

    /// First launch (`PhoneWelcome`), once its lines have risen in.
    func test50_welcome() {
        snap(open("welcome", screen: "screen.welcome"), settle: 1.5)
    }

    /// Today with everything done (`PhoneAllDone`).
    func test51_all_done() {
        let app = open("all-done", screen: "screen.today")
        expect(app.otherElements["today.allDone"], "All done")
        snap(app)
    }

    /// New list over the keyboard, named and a colour picked (`PhoneNewList`).
    func test52_new_list() {
        let app = open("lists", screen: "screen.lists")
        app.buttons["lists.new"].tap()
        let name = app.textFields["newList.name"]
        expect(name, "New list")
        name.typeText("Garden")
        app.buttons["newList.colour.green"].tap()
        snap(app)
    }

    /// The list New list made, empty (`PhoneEmptyList`).
    func test53_empty_list() {
        let app = open("lists", screen: "screen.lists")
        app.buttons["lists.new"].tap()
        let name = app.textFields["newList.name"]
        expect(name, "New list")
        name.typeText("Garden")
        app.buttons["newList.colour.green"].tap()
        app.buttons["newList.create"].tap()
        expect(app.buttons["list.newTask"], "The empty list's New task row")
        snap(app)
    }

    /// The Share sheet's Add to Openlist over a page in Safari (`PhoneShare`):
    /// `OPENLIST_SHARE_URL` names the page, a local one served for the
    /// capture. Safari's own controls are found by their names; where one
    /// isn't, its hierarchy is kept beside the shots.
    func test54_share() {
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
        safari.open(URL(string: runner["OPENLIST_SHARE_URL"] ?? "https://example.com")!)
        Thread.sleep(forTimeInterval: 3)
        func first(_ queries: [XCUIElement], _ what: String) -> XCUIElement? {
            for _ in 0..<10 {
                if let found = queries.first(where: { $0.exists && $0.isHittable }) { return found }
                Thread.sleep(forTimeInterval: 0.5)
            }
            keepHierarchy(safari, as: "hierarchy-\(what)")
            return nil
        }
        let named = { (label: String) in safari.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR identifier == %@", label, label)).firstMatch }
        var share = first([safari.buttons["Share"], named("ShareButton")], "share")
        if share == nil, let more = first([safari.buttons["More"], named("MoreButton"), safari.buttons["Page Menu"], named("Tab Bar Menu")], "more") {
            more.tap()
            share = first([safari.buttons["Share"], safari.cells["Share"], named("Share")], "share-in-menu")
        }
        guard let share else { return require(false, "Safari's Share") }
        share.tap()
        // At the largest sizes the row of apps scrolls to reach it.
        _ = safari.cells.matching(identifier: "shareCell").firstMatch.waitForExistence(timeout: 5)
        for _ in 0..<5 where !named("Openlist").isHittable {
            let screen = safari.frame
            guard let app = safari.cells.matching(identifier: "shareCell").allElementsBoundByIndex
                .first(where: { !$0.frame.isEmpty && screen.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) })
            else { break }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -300, dy: 0)))
        }
        guard let openlist = first([safari.cells["Openlist"], safari.buttons["Openlist"], named("Openlist"),
                                    safari.cells["Openlist Dev"], named("Openlist Dev")], "openlist") else {
            return require(false, "Openlist in the share sheet")
        }
        openlist.tap()
        let add = safari.descendants(matching: .any)["share.add"]
        if !add.waitForExistence(timeout: 10) { keepHierarchy(safari, as: "hierarchy-card") }
        snap(safari, settle: 1.5)
    }

    private func keepHierarchy(_ app: XCUIApplication, as name: String) {
        guard let folder = runner["OPENLIST_CAPTURE_DIR"], !folder.isEmpty else { return }
        try? app.debugDescription.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).txt"),
                                        atomically: true, encoding: .utf8)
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
        if let appearance = runner["OPENLIST_CAPTURE_APPEARANCE"], !appearance.isEmpty {
            app.launchArguments += ["-settings.appearance", appearance]
        }
        if runner["OPENLIST_CAPTURE_REDUCE_MOTION"] == "1" { app.launchArguments += ["-settings.reducesMotion", "YES"] }
        app.launch()
        // The first launch after the simulator boots can be slow.
        expect(app.screen(screen), screen, timeout: 45)
        return app
    }

    // MARK: When things don't work (MacStates)

    /// Voice with the microphone off: "Openlist can't hear you".
    func test70_states_mic_off() {
        let app = open("voice", environment: ["OpenlistMicrophone": "off"], screen: "states.micOff")
        snap(app, settle: 0.8)
    }

    /// The Calendar page before the calendar is allowed.
    func test71_states_calendar() {
        let app = open("calendar", environment: ["OpenlistReviewMeetings": "NO"], screen: "states.calendar")
        snap(app)
    }

    /// Today before the calendar is allowed, where its events would be.
    func test72_states_calendar_today() {
        let app = open("today", environment: ["OpenlistReviewMeetings": "NO"], screen: "states.calendar")
        snap(app)
    }

    /// The Offline line under a list.
    func test73_states_offline() {
        let app = open("list:Reading", environment: ["OpenlistReviewOffline": "1"], screen: "states.offline")
        snap(app)
    }

    /// "Changed on two devices", offered on Today, with a version picked.
    func test74_states_conflict() {
        let app = open("conflict", screen: "states.conflict")
        snap(app, settle: 0.8)
        app.buttons["states.conflict.local"].tap()
        Thread.sleep(forTimeInterval: 0.6)
        keep(XCUIScreen.main.screenshot(), as: shotName + "-picked")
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
