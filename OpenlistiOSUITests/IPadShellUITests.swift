//
//  IPadShellUITests.swift
//  OpenlistiOSUITests
//

import UIKit
import XCTest

@MainActor
final class IPadShellUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testWelcomeKeepsKeyboardCommandsOnTheIntroduction() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession(environment: ["OpenlistReviewEmpty": "1"])
        app.launch()
        app.waitForScreen("screen.welcome", timeout: 45)
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.buttons["welcome.practice"].isHittable)
        XCTAssertFalse(app.screen("screen.capture").exists)
        app.typeKey(".", modifierFlags: .command)
        app.waitForScreenToClose("screen.welcome")
        app.waitForScreen("screen.today")
        XCTAssertTrue(app.buttons["today.add"].isHittable)
        app.typeKey("n", modifierFlags: .command)
        app.waitForScreen("screen.capture")
    }

    func testSidebarUpcomingKeepsThePeriodWhenATaskOpens() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        let upcoming = sidebar("upcoming", in: app)
        upcoming.tap()
        app.waitForScreen("screen.upcoming")
        XCTAssertTrue(upcoming.isSelected)
        app.buttons["upcoming.period.someday"].tap()
        sidebar("today", in: app).tap()
        app.waitForScreen("screen.today")
        upcoming.tap()
        app.waitForScreen("screen.upcoming")
        XCTAssertTrue(app.buttons["upcoming.period.someday"].isSelected)
        let task = app.buttons["Send Jun the photos from Nara"]
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        task.tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(upcoming.isSelected)
        XCTAssertTrue(app.buttons["upcoming.period.someday"].isSelected)
    }

    func testUpcomingOutlineJumpsToSundayAndKeepsAdjacentDates() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        sidebar("upcoming", in: app).tap()
        app.waitForScreen("screen.upcoming")
        app.buttons["upcoming.period.month"].tap()
        XCTAssertTrue(app.buttons["upcoming.filters"].isHittable)
        XCTAssertFalse(app.buttons["upcoming.date"].exists)

        let outline = app.buttons["upcoming.jump"]
        XCTAssertTrue(outline.wait(for: \.isHittable, toEqual: true, timeout: 5))
        outline.tap()
        let sunday = app.buttons["Sunday"]
        XCTAssertTrue(sunday.waitForExistence(timeout: 5))
        XCTAssertEqual(sunday.value as? String, "1 task")
        reviewShot(nil, "upcoming-outline")
        sunday.tap()
        XCTAssertTrue(sunday.waitForNonExistence(timeout: 5))
        let passes = app.buttons["Pick up JR passes at Kyoto Station"]
        XCTAssertTrue(passes.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["Renew passports"].isHittable)
        XCTAssertFalse(app.buttons["upcoming.clear"].exists)
        XCTAssertFalse(app.buttons["upcoming.lists"].exists, "The outline scrolls without opening filters")
        let options = app.buttons.matching(identifier: "upcoming.more")
        XCTAssertEqual(options.count, 1, "Only the visible bar should offer Upcoming options")
        XCTAssertTrue(options.firstMatch.isHittable)
        reviewShot(nil, "upcoming-jumped")

        outline.tap()
        XCTAssertTrue(sunday.waitForExistence(timeout: 5))
        outline.tap()
        XCTAssertTrue(sunday.waitForNonExistence(timeout: 5))
    }

    func testUpcomingKeepsTheSelectedWeekAndFiltersAcrossRotation() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        let upcoming = sidebar("upcoming", in: app)
        upcoming.tap()
        app.waitForScreen("screen.upcoming")
        let month = app.buttons["upcoming.period.month"]
        month.tap()
        app.openUpcomingFilters()
        app.pickFromMenu("upcoming.lists", "Weekend in Kyoto")
        app.pickFromMenu("upcoming.labels", "travel")
        let deadlines = app.buttons["upcoming.deadlines"]
        deadlines.tap()
        let week = app.buttons["upcoming.date"]
        app.pickFromMenu("upcoming.date", "This week")
        let tour = app.buttons["Reserve the Nishiki market tour"]
        XCTAssertTrue(tour.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(week.label.contains("This week") && deadlines.isSelected)
        reviewShot(nil, "upcoming-filtered-landscape")

        XCUIDevice.shared.orientation = .portrait
        sidebar("today", in: app).tap()
        app.waitForScreen("screen.today")
        upcoming.tap()
        app.waitForScreen("screen.upcoming")
        app.openUpcomingFilters()
        XCTAssertTrue(month.isSelected && week.label.contains("This week") && deadlines.isSelected)
        XCTAssertTrue(app.buttons["upcoming.lists"].label.contains("Weekend in Kyoto"))
        XCTAssertTrue(app.buttons["upcoming.labels"].label.contains("travel"))
        XCTAssertTrue(tour.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let other = app.buttons["Fix the dripping bathroom tap"]
        XCTAssertFalse(other.exists)
        reviewShot(nil, "upcoming-filtered-portrait")
        app.buttons["upcoming.clear"].firstMatch.tap()
        XCTAssertTrue(other.waitForExistence(timeout: 5))
        XCTAssertTrue(month.isSelected && week.label.contains("All weeks") && !deadlines.isSelected)
    }

    func testListsOpenTasksKeepsTheSidebarAndDetailTogether() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        let lists = sidebar("lists", in: app)
        lists.tap()
        app.waitForScreen("screen.lists")
        app.buttons["lists.tasks"].tap()
        let task = app.buttons["Renew passports"]
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey("f", modifierFlags: [])
        XCTAssertTrue(app.screen("tray").staticTexts["Flagged “Renew passports”"].waitForExistence(timeout: 5))
        task.tap()
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(lists.isSelected)
        XCTAssertTrue(app.buttons["lists.tasks"].isSelected)
        XCTAssertEqual(app.textFields["detail.title"].value as? String, "Renew passports")
        reviewShot(nil, "ipad-lists-tasks")
    }

    func testSidebarNavigationWithinListsAndSelection() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)

        let lists = sidebar("lists", in: app)
        let find = sidebar("find", in: app)
        lists.tap()
        app.waitForScreen("screen.lists")
        XCTAssertTrue(lists.isSelected)
        find.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(find.isSelected)
        XCTAssertFalse(lists.isSelected)
        find.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(find.isSelected)
        // The sidebar is the way between its places: Find, lit there, has
        // no back link to Lists, another of them.
        XCTAssertFalse(app.buttons["Back to Lists"].exists)
        lists.tap()
        app.waitForScreen("screen.lists")
        XCTAssertTrue(lists.isSelected)

        let list = listShortcut("Weekend in Kyoto", in: app)
        list.tap()
        app.waitForScreen("screen.list")
        XCTAssertTrue(list.isSelected)
        XCTAssertFalse(lists.isSelected)
        XCTAssertFalse(app.buttons["Back to Lists"].exists)
        find.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(find.isSelected)
        XCTAssertFalse(list.isSelected)
        lists.tap()
        app.waitForScreen("screen.lists")
        XCTAssertTrue(lists.isSelected)

        sidebar("inbox", in: app).tap()
        app.waitForScreen("screen.inbox")
        XCTAssertTrue(sidebar("inbox", in: app).isSelected)
        XCTAssertFalse(lists.isSelected)
    }

    func testSidebarAndDetailAreBothUsableInLandscape() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)

        let inbox = sidebar("inbox", in: app)
        let todayTask = app.buttons["Close out Q2 retro actions"]
        XCTAssertTrue(inbox.isHittable)
        XCTAssertTrue(todayTask.isHittable)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertLessThanOrEqual(inbox.frame.maxX, todayTask.frame.minX, "The sidebar and Today occupy separate columns")
        XCTAssertFalse(app.dock("today").exists)

        let find = sidebar("find", in: app)
        find.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(find.isSelected)
        inbox.tap()
        app.waitForScreen("screen.inbox")
        XCTAssertTrue(inbox.isSelected)
        XCTAssertFalse(sidebar("today", in: app).isSelected)
        find.tap()
        app.waitForScreen("screen.find")
        XCTAssertTrue(find.isSelected)

        // Settings opens from Today's More as a sheet sized for the iPad.
        sidebar("today", in: app).tap()
        app.waitForScreen("screen.today")
        app.pickFromMenu("today.options", "Settings")
        let settings = app.waitForScreen("screen.settings")
        XCTAssertLessThan(settings.frame.width, app.frame.width * 0.75, "Settings is a sheet over the window, not its page")
        app.buttons["settings.done"].tap()
        app.waitForScreenToClose("screen.settings")
        XCTAssertTrue(sidebar("today", in: app).isSelected)
    }

    func testKeyboardCancelClosesAboutBeforeSettings() throws {
        try requireIPad()
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        app.pickFromMenu("today.options", "Settings")
        app.waitForScreen("screen.settings")
        app.buttons["settings.appearance"].tap()
        app.waitForScreen("screen.settings.appearance")
        app.buttons["Back to Settings"].tap()
        app.waitForScreen("screen.settings")
        app.swipeUp()
        let about = app.buttons["settings.about"]
        XCTAssertTrue(about.wait(for: \.isHittable, toEqual: true, timeout: 5))
        about.tap()
        let policy = app.buttons["settings.privacyPolicy"]
        XCTAssertTrue(policy.waitForExistence(timeout: 5))

        // The simulator drops XCTest’s Escape key. Use Command-period for Cancel.
        app.typeKey(".", modifierFlags: .command)
        XCTAssertTrue(policy.waitForNonExistence(timeout: 5))
        XCTAssertTrue(about.wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.typeKey(".", modifierFlags: .command)
        app.waitForScreenToClose("screen.settings")
        XCTAssertTrue(app.buttons["today.options"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(sidebar("today", in: app).isSelected)
    }

    func testListShortcutOpensTaskDetailAndKeepsCaptureInThatList() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)

        let list = listShortcut("Weekend in Kyoto", in: app)
        XCTAssertTrue(list.wait(for: \.isHittable, toEqual: true, timeout: 10))
        list.tap()
        app.waitForScreen("screen.list")
        XCTAssertTrue(list.isSelected)
        app.buttons["Renew passports"].tap()
        let detail = app.waitForScreen("screen.taskDetail")
        // A landscape window sets the task in a column beside its list,
        // which stays on show, rather than over it.
        let page = app.screen("screen.list")
        XCTAssertTrue(page.isHittable)
        XCTAssertLessThanOrEqual(page.frame.maxX, detail.frame.minX + 1, "The task opens beside its list")
        XCTAssertTrue(list.isHittable)
        XCTAssertTrue(list.isSelected)
        XCTAssertTrue(app.buttons["pad.capture"].isHittable)
        XCTAssertEqual(app.textFields["detail.title"].value as? String, "Renew passports")
        app.typeKey("1", modifierFlags: .command)
        app.waitForScreen("screen.today")
        XCTAssertTrue(sidebar("today", in: app).wait(for: \.isSelected, toEqual: true, timeout: 5))
        // The sidebar switches before the task column leaves and the
        // window's commands belong to Today. Wait for its own + too.
        let add = app.buttons["pad.capture"]
        XCTAssertTrue(add.wait(for: \.label, toEqual: "New task", timeout: 5))
        XCTAssertTrue(app.buttons["column.close"].waitForNonExistence(timeout: 5))
        // The sidebar and + live outside the tab stack. Wait for a row in
        // Today's new stack to take input before sending the next command.
        let todayTask = app.buttons["Close out Q2 retro actions"]
        XCTAssertTrue(todayTask.wait(for: \.isHittable, toEqual: true, timeout: 10))
        app.typeKey("4", modifierFlags: .command)
        guard list.wait(for: \.isSelected, toEqual: true, timeout: 10) else {
            // Distinguish a lost key from a key that reset the Lists stack.
            reviewShot(nil, "ipad-return-to-list", onFailure: true)
            let stayed = sidebar("today", in: app).isSelected
            let reset = sidebar("lists", in: app).isSelected
            XCTFail("⌘4 did not restore Kyoto. Today selected \(stayed), Lists root selected \(reset), + says \(add.label)")
            return
        }
        app.waitForScreen("screen.list")
        app.waitForScreen("screen.taskDetail")
        expectTitle("Renew passports", in: app)
        // Another row picked in the list takes the column's place.
        app.buttons["Book the ryokan"].tap()
        expectTitle("Book the ryokan", in: app)
        // Scrolled, the column's compact bar keeps its ×.
        app.screen("screen.taskDetail").swipeUp()
        let close = app.buttons["column.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertEqual(close.label, "Close")
        close.tap()
        app.waitForScreenToClose("screen.taskDetail")
        app.waitForScreen("screen.list")

        XCTAssertTrue(add.wait(for: \.label, toEqual: "New task in Weekend in Kyoto", timeout: 5))
        add.tap()
        let capture = app.waitForScreen("screen.capture")
        // M2's New task says where it adds under its field ("Today · in
        // Weekend in Kyoto").
        let destination = capture.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Weekend in Kyoto")).firstMatch
        XCTAssertTrue(destination.waitForExistence(timeout: 5))
        // No Cancel on the sheet: a tap outside its popover puts it away.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.12)).tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(list.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(list.isSelected)
    }

    func testSectionActionsOpenOneInlineEditorAndKeepDraftsWithTheirHeadings() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistDocumentFixture": "1", "OpenlistOpenRoute": "list:Document review",
        ])
        app.launch()
        app.waitForScreen("screen.list", timeout: 30)

        let first = app.buttons["Add task under Before we go"]
        let second = app.buttons["Add task under In Kyoto"]
        let heading = app.buttons["Before we go"]
        let field = app.textFields["list.inlineTaskField"]
        XCTAssertFalse(field.exists)
        for (button, section) in [(first, heading), (second, app.buttons["In Kyoto"])] {
            XCTAssertTrue(button.isHittable)
            XCTAssertEqual(button.frame.midY, section.frame.midY, accuracy: 1)
            XCTAssertEqual(button.frame.width, 44, accuracy: 1, "The section action is a glyph in the heading")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertGreaterThan(button.frame.minX, section.frame.maxX)
        }
        reviewShot(nil, "ipad-section-actions")

        first.tap()
        XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["pad.capture"].waitForNonExistence(timeout: 5))
        app.type("Buy train tickets", into: field)
        second.tap()
        XCTAssertEqual(app.textFields.matching(identifier: "list.inlineTaskField").count, 1)
        XCTAssertEqual(field.label, "Task name under In Kyoto")
        // On a smaller iPad the keyboard can take the previous section off screen.
        app.buttons["Close task entry"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        let resume = app.buttons["Continue task under Before we go"]
        XCTAssertTrue(resume.wait(for: \.isHittable, toEqual: true, timeout: 5))
        resume.tap()
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Buy train tickets"),
                                                 object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [restored], timeout: 5), .completed)
        app.type("\n", into: field)
        let tray = app.screen("tray")
        XCTAssertTrue(tray.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(field.frame.maxY, tray.frame.minY, "Undo must clear the next task")
        let task = app.buttons["Buy train tickets"]
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(task.frame.midY, heading.frame.midY)
        XCTAssertLessThan(task.frame.midY, app.buttons["In Kyoto"].frame.midY)
        XCTAssertTrue(field.isHittable, "Return keeps the same section ready for another task")
        reviewShot(nil, "ipad-section-editor")
        app.buttons["Close task entry"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["pad.capture"].waitForExistence(timeout: 5))
        XCTAssertTrue(first.exists)
        heading.tap()
        XCTAssertTrue(first.waitForNonExistence(timeout: 5))
        XCTAssertTrue(second.isHittable)
    }

    func testNewTaskKeepsItsToolbarAndDraftAcrossVoiceAndDate() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistDocumentFixture": "1", "OpenlistOpenRoute": "list:Document review",
            "OpenlistMicrophone": "off",
        ])
        app.launch()
        app.waitForScreen("screen.list", timeout: 30)

        app.buttons["pad.capture"].tap()
        app.waitForScreen("screen.capture")
        let mic = app.buttons["capture.voice"]
        let add = app.buttons["capture.add"]
        XCTAssertFalse(add.isEnabled)
        var previous: CGRect?
        for id in ["dueDate", "list", "label", "flag", "addNote", "voice", "add"] {
            let frame = app.buttons["capture.\(id)"].frame
            XCTAssertEqual(frame.width, 44, accuracy: 1, id)
            XCTAssertEqual(frame.height, 44, accuracy: 1, id)
            if let previous {
                XCTAssertEqual(previous.midY, frame.midY, accuracy: 1, id)
                XCTAssertLessThanOrEqual(previous.maxX, frame.minX, id)
            }
            previous = frame
        }
        reviewShot(nil, "ipad-new-task")
        let field = app.textViews["capture.field"]
        let title = "Order flowers"
        app.type(title, into: field)
        let toolbarBottom = add.frame.maxY
        mic.tap()
        app.waitForScreen("states.micOff")
        app.buttons["states.micOff.type"].tap()
        app.waitForScreenToClose("states.micOff")
        app.buttons["capture.addNote"].tap()
        let note = app.textViews["capture.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        // Type immediately after Add note. Return adds a line, and the fifth
        // line scrolls inside the note so the toolbar stays in reach.
        let line = note.frame.height
        let details = "Ask for tulips\nYellow or white\n10 stems\nPaper wrapping\nPick up at five"
        app.type(details, into: note)
        XCTAssertEqual(note.frame.height, line * 4, accuracy: 2)
        XCTAssertLessThanOrEqual(note.frame.maxY, mic.frame.minY)
        XCTAssertEqual(add.frame.maxY, toolbarBottom, accuracy: 2, "The note grows above the toolbar")
        XCTAssertTrue(add.isHittable)
        reviewShot(nil, "ipad-task-note")
        app.buttons["capture.dueDate"].tap()
        let back = app.buttons["capture.backToTask"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        let dateTitle = app.staticTexts[title]
        XCTAssertTrue(back.isHittable)
        XCTAssertGreaterThanOrEqual(back.frame.width, 44)
        XCTAssertGreaterThanOrEqual(dateTitle.frame.minX, back.frame.maxX)
        reviewShot(nil, "ipad-task-date")
        back.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, title)
        XCTAssertEqual(note.value as? String, details)
        XCTAssertTrue(add.isEnabled)
        add.tap()
        app.waitForScreenToClose("screen.capture")
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5))
    }

    func testLargeTextKeepsTheActiveNoteAboveTheToolbar() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistOpenRoute": "list:Weekend in Kyoto",
            "OpenlistCaptureText": "Check the measurements for the linen curtains in the guest bedroom",
        ])
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        app.waitForScreen("screen.list", timeout: 30)
        app.buttons["pad.capture"].tap()
        app.waitForScreen("screen.capture")
        app.buttons["capture.addNote"].tap()
        let note = app.textViews["capture.note"]
        // A text view can accept typing while scrolled out of sight.
        XCTAssertTrue(note.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let line = note.frame.height
        let details = "Check sizes\nMatch the sample\nInclude delivery"
        app.type(details, into: note)
        XCTAssertEqual(note.value as? String, details)
        XCTAssertTrue(note.isHittable)
        XCTAssertEqual(note.frame.height, line * 2, accuracy: 2)
        XCTAssertGreaterThanOrEqual(note.frame.minY, app.screen("screen.capture").frame.minY)
        XCTAssertLessThanOrEqual(note.frame.maxY, app.buttons["capture.voice"].frame.minY)
        XCTAssertTrue(app.buttons["capture.cancel"].isHittable)
        XCTAssertTrue(app.buttons["capture.add"].isHittable)
        reviewShot(nil, "ipad-note-large-text")
    }

    func testHandoffSelectionFollowsTheTaskAcrossRotation() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession(environment: [
            "OpenlistOpenRoute": "task:Book the ryokan", "OpenlistReviewHandoff": "connected",
        ])
        app.launch()
        let detail = app.waitForScreen("screen.taskDetail", timeout: 45)
        let list = listShortcut("Weekend in Kyoto", in: app)
        XCTAssertTrue(list.isSelected)
        XCTAssertTrue(sidebar("handoffs", in: app).isHittable)
        let ask = app.buttons["detail.handoff"]
        XCTAssertTrue(ask.wait(for: \.isHittable, toEqual: true, timeout: 10))
        ask.tap()
        let actions = app.buttons["handoff.actions"]
        XCTAssertTrue(actions.waitForExistence(timeout: 10))
        actions.tap()
        app.buttons["handoff.checklist"].tap()
        let send = app.buttons["handoff.send"]
        XCTAssertTrue(send.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        send.tap()
        let item = app.buttons["detail.include.1"]
        let add = app.buttons["detail.addSteps"]
        XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertGreaterThanOrEqual(item.frame.minX, detail.frame.minX)
        XCTAssertLessThanOrEqual(item.frame.maxX, detail.frame.maxX)
        item.tap()
        XCTAssertEqual(add.label, "Add 3 steps")
        reviewShot(nil, "ipad-handoff-steps")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertTrue(list.isSelected)
        XCTAssertEqual(item.value as? String, "Excluded")
        XCTAssertEqual(add.label, "Add 3 steps")
        app.buttons["detail.handoffStatus"].tap()
        let save = app.buttons["handoff.apply"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertEqual(save.label, "Add 3 steps")
        app.buttons["handoff.close"].tap()
        XCTAssertTrue(add.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertEqual(item.value as? String, "Excluded")
    }

    func testRotatingKeepsTheListAndTaskOpenedAtLaunch() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "task:Renew passports"])
        app.launch()
        let detail = app.waitForScreen("screen.taskDetail", timeout: 20)
        XCTAssertLessThan(app.frame.width, app.frame.height)
        // Portrait keeps the sidebar beside the main column, which is too
        // narrow for two pages: the task opens over its list there, its
        // list still lit in the sidebar.
        let list = listShortcut("Weekend in Kyoto", in: app)
        XCTAssertTrue(list.wait(for: \.isHittable, toEqual: true, timeout: 10), "The sidebar stays beside the page")
        XCTAssertTrue(list.isSelected)
        XCTAssertGreaterThanOrEqual(detail.frame.minX, list.frame.maxX, "The task is in the main column")
        let page = app.screen("screen.list")
        XCTAssertFalse(page.exists && page.isHittable, "The task opens over its list")

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(list.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertTrue(list.isSelected)
        XCTAssertEqual(app.textFields["detail.title"].value as? String, "Renew passports")
        XCTAssertTrue(page.wait(for: \.isHittable, toEqual: true, timeout: 10))
        app.buttons["column.close"].tap()
        app.waitForScreenToClose("screen.taskDetail")
        app.waitForScreen("screen.list")
    }

    /// A task's History opens inside the task's column, the list still
    /// beside it, and its back goes to the task.
    func testHistoryOpensInsideTheTaskColumn() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "task:Renew passports"])
        app.launch()
        let detail = app.waitForScreen("screen.taskDetail", timeout: 20)
        let page = app.screen("screen.list")
        XCTAssertTrue(page.wait(for: \.isHittable, toEqual: true, timeout: 10))
        let column = detail.frame
        // History is in the task's ⋯.
        app.buttons["detail.more"].tap()
        app.buttons["Task history"].tap()
        let historyPage = app.waitForScreen("screen.taskHistory")
        XCTAssertTrue(page.isHittable, "The list stays beside the task's History")
        XCTAssertEqual(historyPage.frame.minX, column.minX, accuracy: 1, "History opens inside the task's column")
        XCTAssertEqual(historyPage.frame.width, column.width, accuracy: 1)
        app.buttons["Back to Renew passports"].tap()
        app.waitForScreenToClose("screen.taskHistory")
        app.waitForScreen("screen.taskDetail")
        XCTAssertTrue(page.isHittable)
    }

    /// Portrait keeps the sidebar beside the page as landscape does
    /// (`Pad`), with Today alone in the main column: no hours beside it.
    func testPortraitKeepsTheSidebarBesideThePage() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = XCUIApplication.reviewSession()
        app.launch()
        let today = app.waitForScreen("screen.today", timeout: 20)
        XCTAssertLessThan(app.frame.width, app.frame.height)
        let inbox = sidebar("inbox", in: app)
        XCTAssertTrue(inbox.isHittable, "The sidebar is beside the page in portrait")
        XCTAssertGreaterThanOrEqual(today.frame.minX, inbox.frame.maxX, "Today is beside the sidebar")
        XCTAssertFalse(app.screen("screen.timeline").exists, "Today has no hours beside it")
        XCTAssertFalse(app.dock("today").exists)
        inbox.tap()
        app.waitForScreen("screen.inbox")
        XCTAssertTrue(inbox.isSelected)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(inbox.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertTrue(inbox.isSelected)
    }

    /// Today as `Pad` draws it: the sidebar's search, Today lit with its
    /// ring, Upcoming, Inbox, Calendar, Lists, then the lists. The page's
    /// More, title, the Inbox's pill, Up next's Start focus, rows that
    /// complete, Tonight, and the + at the bottom right.
    func testTodayIsLaidOutAsThePadArtboard() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        let today = app.waitForScreen("screen.today", timeout: 20)

        let search = sidebar("find", in: app)
        let todayRow = sidebar("today", in: app)
        let calendar = sidebar("calendar", in: app)
        let lists = sidebar("lists", in: app)
        let inbox = sidebar("inbox", in: app)
        let kyoto = listShortcut("Weekend in Kyoto", in: app)
        XCTAssertTrue(todayRow.isSelected)
        XCTAssertTrue((todayRow.value as? String)?.hasSuffix("% done") == true, "Today's row carries its ring")
        XCTAssertTrue((inbox.value as? String)?.hasSuffix("to file") == true, "The Inbox carries its count")
        let upcoming = sidebar("upcoming", in: app)
        let rows = [search, todayRow, upcoming, inbox, calendar, lists, kyoto].map(\.frame)
        XCTAssertTrue(zip(rows, rows.dropFirst()).allSatisfy { $0.minY < $1.minY },
                      "Search, Today, Upcoming, Inbox, Calendar, Lists, then the lists")
        XCTAssertEqual(todayRow.frame.maxY, upcoming.frame.minY, accuracy: 3)
        for frame in rows { XCTAssertGreaterThanOrEqual(frame.height, 44) }

        let more = app.buttons["today.options"]
        XCTAssertEqual(more.label, "More")
        XCTAssertGreaterThan(more.frame.minX, today.frame.midX, "More is at the top right")
        XCTAssertTrue(app.buttons["today.toFile"].exists)
        XCTAssertLessThan(app.buttons["today.toFile"].frame.width, today.frame.width / 2, "The pill fits its words")
        XCTAssertTrue(app.buttons["today.upNext.play"].exists)
        XCTAssertTrue(app.buttons["Complete Close out Q2 retro actions"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["today.tonight"].exists)

        let plus = app.buttons["pad.capture"]
        XCTAssertEqual(plus.label, "New task")
        XCTAssertEqual(plus.frame.width, 60, accuracy: 1)
        XCTAssertEqual(app.frame.maxX - plus.frame.maxX, 48, accuracy: 2, "The + is 48 pt from the window edge")
        XCTAssertGreaterThan(plus.frame.minY, app.frame.height * 0.8, "The + is at the bottom")
    }

    /// The hardware keyboard: the Mac's place keys and Find alias.
    /// The arrows pick a row, F flags it, E ticks it and Space starts a new task.
    func testHardwareKeysMoveAndComplete() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launchArguments += ["-settings.undoDwellSeconds", "8"]
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)

        app.typeKey("2", modifierFlags: .command)
        app.waitForScreen("screen.calendar")
        XCTAssertTrue(sidebar("calendar", in: app).isSelected)
        app.typeKey("3", modifierFlags: .command)
        app.waitForScreen("screen.inbox")
        app.typeKey("4", modifierFlags: .command)
        app.waitForScreen("screen.lists")
        XCTAssertTrue(sidebar("lists", in: app).isSelected)
        app.typeKey("5", modifierFlags: .command)
        app.waitForScreen("screen.upcoming")
        XCTAssertTrue(sidebar("upcoming", in: app).isSelected)
        app.typeKey("k", modifierFlags: .command)
        app.waitForScreen("screen.find")
        app.typeKey("1", modifierFlags: .command)
        app.waitForScreen("screen.today")

        XCTAssertTrue(app.buttons["Complete Close out Q2 retro actions"].waitForExistence(timeout: 5))
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey("f", modifierFlags: [])
        XCTAssertTrue(app.screen("tray").staticTexts["Flagged “Close out Q2 retro actions”"].waitForExistence(timeout: 5))
        app.typeKey("f", modifierFlags: [])
        XCTAssertTrue(app.screen("tray").staticTexts["Unflagged “Close out Q2 retro actions”"].waitForExistence(timeout: 5))
        app.typeKey("e", modifierFlags: [])
        XCTAssertTrue(app.buttons["row.undo"].waitForExistence(timeout: 5), "E completes the row the keys are on")
        // Up goes back to it, and E takes the tick back while it dwells.
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.upArrow, modifierFlags: [])
        app.typeKey("e", modifierFlags: [])
        XCTAssertTrue(app.buttons["row.undo"].waitForNonExistence(timeout: 5), "E again takes the tick back")
        XCTAssertTrue(app.buttons["Complete Close out Q2 retro actions"].exists)
        app.typeKey(" ", modifierFlags: [])
        app.waitForScreen("screen.capture")
    }

    /// Today's ring in the sidebar opens Activity, Today staying lit.
    func testTodaysRingOpensActivity() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        let today = sidebar("today", in: app)
        // The ring sits 12 pt in, 20 pt wide, in the row's middle.
        today.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 22, dy: today.frame.height / 2)).tap()
        app.waitForScreen("screen.activity")
        XCTAssertTrue(today.isSelected, "Activity is Today's")
    }

    /// ⌘N from a task's page, which has the whole column in portrait and
    /// puts the + away, still opens New task, and putting it away (a tap
    /// outside its popover: the sheet has no Cancel) gives the keys
    /// back.
    func testNewTaskFromATaskPageInPortrait() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "task:Renew passports"])
        app.launch()
        app.waitForScreen("screen.taskDetail", timeout: 20)
        XCTAssertFalse(app.buttons["pad.capture"].exists, "The task's page has the + away, out of reach")
        app.typeKey("n", modifierFlags: .command)
        app.waitForScreen("screen.capture")
        // Esc there only toggles the simulator's on-screen keyboard.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.15)).tap()
        app.waitForScreenToClose("screen.capture")
        // A disappearing popover can still own the keyboard. The underlying
        // task and sidebar must be accessible again before sending a key.
        expectTitle("Renew passports", in: app)
        XCTAssertTrue(sidebar("today", in: app).wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.typeKey("1", modifierFlags: .command)
        app.waitForScreen("screen.today")
    }

    func testPinchingCalendarKeepsTheSidebarUsable() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        let calendar = sidebar("calendar", in: app)
        calendar.tap()
        let days = app.waitForScreen("screen.calendar")
        reviewShot(nil, "ipad-agenda", settle: 400_000)
        days.pinch(withScale: 1.6, velocity: 1.2)
        app.waitForScreen("screen.timeline")
        XCTAssertTrue(calendar.isSelected)
        XCTAssertTrue(app.buttons["timeline.days"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        reviewShot(nil, "ipad-day", settle: 400_000)
        app.screen("timeline.card").pinch(withScale: 0.5, velocity: -1.2)
        app.waitForScreen("screen.calendar")
        XCTAssertTrue(calendar.isSelected)
        XCUIDevice.shared.orientation = .portrait
        let date = app.buttons["calendar.date.1"]
        XCTAssertTrue(date.wait(for: \.isHittable, toEqual: true, timeout: 5))
        reviewShot(app, "ipad-agenda-portrait", settle: 400_000)
        date.tap()
        app.waitForScreen("screen.timeline")
        XCTAssertTrue(date.wait(for: \.isSelected, toEqual: true, timeout: 5))
        reviewShot(app, "ipad-tomorrow-portrait", settle: 400_000)
        app.buttons["timeline.returnToToday"].tap()
        XCTAssertTrue(app.buttons["calendar.date.0"].wait(for: \.isSelected, toEqual: true, timeout: 5))
        reviewShot(app, "ipad-day-portrait", settle: 400_000)
        sidebar("today", in: app).tap()
        app.waitForScreen("screen.today")
    }

    func testPlanningBesideTheHours() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 45)
        sidebar("calendar", in: app).tap()
        app.waitForScreen("screen.calendar")
        app.buttons["calendar.date.0"].tap()
        app.waitForScreen("screen.timeline")
        let hours = app.screen("timeline.card")
        let task = app.buttons.matching(identifier: "plan.chip").firstMatch
        XCTAssertTrue(task.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertGreaterThanOrEqual(task.frame.minX, hours.frame.maxX, "The planning list sits beside the hours")
        let title = task.label.components(separatedBy: ", ").dropLast().joined(separator: ", ")
        let time = hours.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.63))
        task.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 1.2, thenDragTo: time, withVelocity: .slow, thenHoldForDuration: 1.0)
        let planned = app.screen("tray").staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Planned “\(title)” · Today"))
        XCTAssertTrue(planned.firstMatch.waitForExistence(timeout: 5))
        reviewShot(nil, "ipad-planned", settle: 400_000)
    }

    /// Rows drag onto Today to be planned for today, and onto a day of
    /// Calendar to be dated it.
    func testDraggingARowOntoTodayAndACalendarDay() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        listShortcut("Weekend in Kyoto", in: app).tap()
        app.waitForScreen("screen.list")
        let passports = app.buttons["Renew passports"]
        drag(passports, onto: sidebar("today", in: app))
        let today = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "“Renew passports” planned for today")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 8), "Dropped on Today, it's planned for today")

        sidebar("calendar", in: app).tap()
        app.waitForScreen("screen.calendar")
        let ryokan = app.buttons["Book the ryokan"]
        let dates = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'calendar.date.'"))
        XCTAssertEqual(dates.count, 7, "Every day in the chosen week is a date target, empty ones too")
        // Today's, far enough up that the held row lifts out of its menu,
        // and clear of the page's foot, where a drag scrolls the page.
        let day = app.buttons["calendar.date.0"]
        drag(ryokan, onto: day)
        let dated = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "“Book the ryokan” planned for today")).firstMatch
        XCTAssertTrue(dated.waitForExistence(timeout: 8), "Dropped on a day, it's dated that day")
    }

    /// A page's own sheet has the keys: ↓ and E under it move and tick
    /// nothing behind it, and once it's gone they're the page's again.
    func testKeysStandBackForAPagesSheet() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        listShortcut("Weekend in Kyoto", in: app).tap()
        app.waitForScreen("screen.list")
        app.buttons["list.icon"].tap()
        let sheet = app.descendants(matching: .any)["sheet.appearance"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey("e", modifierFlags: [])
        let top = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01))
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 600)))
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["row.undo"].exists, "Nothing behind the sheet was ticked")
        XCTAssertTrue(app.buttons["Complete Renew passports"].exists)

        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey("e", modifierFlags: [])
        XCTAssertTrue(app.buttons["row.undo"].waitForExistence(timeout: 5), "The keys are the page's again")
    }

    /// Rows drag onto the sidebar's lists to move there.
    func testDraggingARowOntoAListMovesIt() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        let row = app.buttons["Close out Q2 retro actions"]
        let home = listShortcut("Home", in: app)
        drag(row, onto: home)
        // The drop loads the item provider asynchronously. Wait for the
        // move to finish before opening its destination and checking the row.
        let moved = app.screen("tray").staticTexts["Moved “Close out Q2 retro actions” to Home"]
        XCTAssertTrue(moved.waitForExistence(timeout: 8), "Home accepted the drop")
        home.tap()
        app.waitForScreen("screen.list")
        XCTAssertTrue(app.screen("screen.list").buttons["Close out Q2 retro actions"].waitForExistence(timeout: 8),
                      "The row moved to the list it was dropped on")
    }

    /// On an iPad the Inbox files as on a phone: File N tasks opens Filing
    /// as the Inbox's page beside the sidebar, its way back naming the
    /// Inbox; filing a card moves on to the next, and the Inbox's count
    /// follows in the sidebar.
    func testTheInboxFilesThroughFiling() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "inbox"])
        app.launch()
        app.waitForScreen("screen.inbox", timeout: 20)
        XCTAssertTrue(app.waitForInboxToFile(6))
        app.buttons["inbox.triage"].tap()
        let filing = app.waitForScreen("screen.triage")
        let inbox = sidebar("inbox", in: app)
        XCTAssertTrue(inbox.isHittable, "Filing is the Inbox's page, beside the sidebar")
        XCTAssertTrue(inbox.isSelected)
        XCTAssertGreaterThanOrEqual(filing.frame.minX, inbox.frame.maxX)
        XCTAssertEqual(app.buttons["triage.close"].label, "Inbox", "Its way back names the page under it")
        let title = app.buttons["triage.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let first = title.label
        app.buttons["triage.next"].tap()
        let next = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", first), object: title)
        XCTAssertEqual(XCTWaiter().wait(for: [next], timeout: 5), .completed, "Filing moves on to the next card")
        let five = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "5 to file"), object: inbox)
        XCTAssertEqual(XCTWaiter().wait(for: [five], timeout: 5), .completed)
        app.buttons["triage.close"].tap()
        app.waitForScreen("screen.inbox")
    }

    func testTrashShortcutMovesOnlyTheCurrentUndatedCard() throws {
        try requireIPad()
        let app = XCUIApplication.reviewSession(environment: ["OpenlistOpenRoute": "triage:undated"])
        app.launch()
        app.waitForScreen("screen.triage", timeout: 20)
        XCTAssertTrue(app.buttons["triage.trash"].isHittable)
        let title = app.buttons["triage.title"]
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertFalse(app.screen("tray").exists, "Plain Delete requires a focused row")
        XCTAssertEqual(title.label, "Finish The Overstory")
        app.buttons["triage.day"].tap()
        XCTAssertTrue(app.buttons["dateSheet.tomorrow"].waitForExistence(timeout: 5))
        app.typeKey("d", modifierFlags: [.command, .shift])
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(app.screen("dateSheet").waitForNonExistence(timeout: 5))
        XCTAssertEqual(title.label, "Finish The Overstory", "The picker owns the keyboard")
        XCTAssertTrue(app.buttons["triage.next"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        app.typeKey("d", modifierFlags: [.command, .shift])
        XCTAssertTrue(app.screen("tray").staticTexts["Moved “Finish The Overstory” to Trash"].waitForExistence(timeout: 5))
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Start Piranesi", timeout: 5))
        XCTAssertEqual(app.descendants(matching: .any)["triage.position"].label, "2 of 3")
        app.buttons["tray.action"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Finish The Overstory", timeout: 5))
        XCTAssertFalse(app.buttons["triage.next"].isEnabled, "Trash never applied the draft day")
        // After Undo and a tap, the menu must follow the new card.
        app.buttons["triage.trash"].tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Start Piranesi", timeout: 5))
        app.typeKey("d", modifierFlags: [.command, .shift])
        XCTAssertTrue(app.screen("tray").staticTexts["Moved “Start Piranesi” to Trash"].waitForExistence(timeout: 5))
        XCTAssertTrue(title.wait(for: \.label, toEqual: "Share the OKR draft with leads", timeout: 5))
        XCTAssertEqual(app.descendants(matching: .any)["triage.position"].label, "3 of 3")
    }

    /// ⋯ → Select tasks puts the page in selection: the + gives its place
    /// to the select bar, over the main column and not the sidebar, its
    /// foot level with where the + was; Done brings the + back.
    func testSelectingPutsTheSelectBarInThePlusPlace() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        let today = app.waitForScreen("screen.today", timeout: 20)
        let plus = app.buttons["pad.capture"]
        XCTAssertTrue(plus.waitForExistence(timeout: 5))
        let plusFoot = plus.frame.maxY
        app.pickFromMenu("today.options", "Select tasks")
        XCTAssertTrue(app.staticTexts["0 selected"].waitForExistence(timeout: 5), "Today selects from its menu")
        XCTAssertTrue(plus.waitForNonExistence(timeout: 5), "The + gives the select bar its place")
        let bar = app.descendants(matching: .any)["select.bar"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        let sidebarEdge = sidebar("find", in: app).frame.maxX
        XCTAssertGreaterThan(bar.frame.minX, sidebarEdge, "Over the main column, clear of the sidebar")
        XCTAssertEqual(bar.frame.midX, (today.frame.minX + app.frame.maxX) / 2, accuracy: 40,
                       "Centred over the main column")
        XCTAssertEqual(bar.frame.maxY, plusFoot, accuracy: 24, "Level with where the + was")
        // A row picked, the bar acts on it.
        app.buttons["Close out Q2 retro actions"].tap()
        XCTAssertTrue(app.staticTexts["1 selected"].waitForExistence(timeout: 5))
        let flag = app.buttons["select.Flag"]
        XCTAssertTrue(flag.isEnabled && flag.isHittable)
        app.buttons["select.Move to list"].tap()
        let cancel = app.buttons["listPicker.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        app.searchFields.firstMatch.tap()
        cancel.tap()
        XCTAssertTrue(flag.wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.buttons["select.done"].firstMatch.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        XCTAssertTrue(plus.waitForExistence(timeout: 5), "The + is back as the selection ends")
    }

    /// Open the system context menu once. Move through its date sheet
    /// and verify that Undo brings the row back to Today.
    func testSecondaryClickOpensTaskActions() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        let row = app.buttons["Close out Q2 retro actions"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.withoutAnimationWait {
            row.press(forDuration: 1.2)
            for item in ["Change date…", "Move to list…", "Flag", "Start focus", "Copy link",
                         "Move to Trash"] {
                XCTAssertTrue(app.buttons[item].firstMatch.waitForExistence(timeout: 5), "The menu offers \(item)")
            }
            reviewShot(nil, "ipad-task-menu")
            app.buttons["Change date…"].firstMatch.tap()
        }
        app.waitForScreen("dateSheet")
        reviewShot(nil, "ipad-change-date")
        app.buttons["dateSheet.tomorrow"].tap()
        XCTAssertTrue(app.screen("tray").staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Moved'")).firstMatch
            .waitForExistence(timeout: 5), "Moved, with Undo")
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "The task moved off Today")
        app.buttons["tray.action"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Undo restores the task to Today")
    }

    /// ⋯ → Search beside the sidebar opens the sidebar's own Search, the
    /// Find page, lit there, not the phone's Search over everything.
    func testSearchFromTheMenuIsTheSidebarsFind() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        app.pickFromMenu("today.options", "Search")
        app.waitForScreen("screen.find")
        XCTAssertTrue(sidebar("find", in: app).isSelected)
        XCTAssertFalse(app.screen("screen.search").exists)
    }

    /// Beside the sidebar Today follows the `Pad` artboard: what's done
    /// today stays struck through on the page, with no Done today fold, and
    /// a deadline reads "Due today"; a task due today by its deadline stays
    /// on Today moved to tomorrow.
    func testTodayKeepsDoneTasksAndDeadlinesAsThePadArtboard() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        XCTAssertTrue(app.buttons["Reopen Standup notes"].waitForExistence(timeout: 5), "Done today, on the page")
        XCTAssertFalse(app.descendants(matching: .any)["today.done"].exists, "No Done today fold")
        let deadline = app.buttons["task.due.Reserve the Nishiki market tour"]
        XCTAssertTrue(deadline.waitForExistence(timeout: 5))
        XCTAssertEqual(deadline.value as? String, "Due today")

        // Move its planned day in the task column. The deadline stays put.
        app.buttons["Reserve the Nishiki market tour"].tap()
        app.waitForScreen("screen.taskDetail")
        let date = app.buttons["detail.when"]
        date.tap()
        app.waitForScreen("dateSheet")
        app.buttons["dateSheet.tomorrow"].tap()
        app.waitForScreenToClose("dateSheet")
        XCTAssertTrue(date.label.contains("Tomorrow"), "The planned day changed")
        app.buttons["column.close"].tap()
        app.waitForScreenToClose("screen.taskDetail")
        XCTAssertTrue(app.buttons["Complete Reserve the Nishiki market tour"].waitForExistence(timeout: 5),
                      "Its deadline keeps it on Today")
        XCTAssertEqual(deadline.value as? String, "Due today")
    }

    /// A repeat finished today, gone on to next week, stays on the iPad's
    /// Today drawn as the done rows around it (`Pad`): at their edge, their
    /// height, its title alone; grouped by list, under its own list.
    func testAFinishedRepeatStaysAsTheDoneRowsAre() throws {
        try requireIPad()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.reviewSession()
        app.launch()
        app.waitForScreen("screen.today", timeout: 20)
        let title = "Ask Mika to water the planters"
        let tick = app.buttons["Complete \(title)"]
        XCTAssertTrue(tick.waitForExistence(timeout: 5))
        tick.tap()
        // Once its tick is written, the task is next week's and the day
        // keeps what was done.
        let saved = app.buttons.matching(NSPredicate(format: "label == %@ AND value BEGINSWITH 'Completed'", title)).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 20), "The finished repeat stays on the page")
        XCTAssertFalse(app.buttons["Complete \(title)"].exists, "Gone on to its next day")
        XCTAssertTrue((saved.value as? String)?.hasPrefix("Completed, Weekend in Kyoto") == true, "Says where it was done")
        // As the done row of Standup notes: the ring at the same edge, the
        // row as tall, to the same end.
        let reopen = app.buttons["Reopen Standup notes"]
        let standup = app.buttons["Standup notes"].firstMatch
        XCTAssertTrue(reopen.exists && standup.exists)
        XCTAssertEqual(saved.frame.minX, reopen.frame.midX - 11, accuracy: 1.5, "Its ring where the done rows' are")
        XCTAssertEqual(saved.frame.maxX, standup.frame.maxX, accuracy: 1, "To the rows' end")
        XCTAssertEqual(saved.frame.height, standup.frame.height, accuracy: 1, "As tall as a done row")
        reviewShot(nil, "ipad-today-finished-repeat")

        app.buttons["today.options"].tap()
        app.buttons["Group by list"].tap()
        // Read the row and headings from the same layout. A live XCTest
        // query for every property used to rescan the entire window.
        var elements = try app.snapshot().children
        var completedTop: CGFloat?
        var shortcuts: [String: CGFloat] = [:]
        var labels: [(name: String, frame: CGRect)] = []
        while let element = elements.popLast() {
            if element.identifier.hasPrefix("sidebar.list.") { shortcuts[element.label] = element.frame.maxX }
            if element.elementType == .staticText { labels.append((element.label, element.frame)) }
            if element.elementType == .button, element.label == title,
               (element.value as? String)?.hasPrefix("Completed") == true {
                completedTop = element.frame.minY
            }
            elements += element.children
        }
        let taskTop = try XCTUnwrap(completedTop, "Grouping keeps the completed repeat on Today")
        let list = "Weekend in Kyoto"
        let sidebarEdge = try XCTUnwrap(shortcuts[list])
        let headers = labels.filter { $0.frame.minX > sidebarEdge && shortcuts[$0.name] != nil }
        // Kyoto also has a Tonight group further down. Accessibility
        // traversal order need not match the order on the screen.
        let first = headers.filter { $0.name == list }.min { $0.frame.minY < $1.frame.minY }
        let header = try XCTUnwrap(first, "Grouped under Weekend in Kyoto")
        XCTAssertGreaterThan(taskTop, header.frame.maxY, "Under its list")
        let between = headers.filter { $0.frame.minY > header.frame.maxY && $0.frame.maxY < taskTop }
        XCTAssertTrue(between.isEmpty, "Unexpected list headings above the row: \(between.map(\.name))")
        reviewShot(nil, "ipad-today-finished-repeat-grouped")
    }

    private func expectTitle(_ title: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let field = app.textFields["detail.title"]
        let shows = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", title), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [shows], timeout: 10), .completed, "The task column shows \(title)",
                       file: file, line: line)
    }

    private func requireIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "The sidebar is an iPad layout")
    }

    /// Lift clear of the row's swipe gesture and leave time for the drop
    /// target to highlight. Holding on the right keeps the sidebar clear.
    private func drag(_ row: XCUIElement, onto target: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 5), file: file, line: line)
        XCTAssertTrue(target.wait(for: \.isHittable, toEqual: true, timeout: 5), file: file, line: line)
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
            .press(forDuration: 1.2, thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 2)
    }

    private func sidebar(_ item: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "sidebar.\(item)").firstMatch
    }

    private func listShortcut(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@",
                                                               "sidebar.list.", title)).firstMatch
    }
}
