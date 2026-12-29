//
//  PadWorkspaceTests.swift
//  OpenlistiOSTests
//

import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import OpenlistiOS

/// The iPad's workspace (`Pad`): which windows keep the sidebar, and the
/// keys' row moving through a page's rows.
@MainActor
struct PadWorkspaceTests {
    /// The sidebar holds where the main column keeps a phone's measure
    /// beside it: an 11-inch and a 13-inch iPad either way round, and an
    /// iPad mini upright; a 13-inch iPad's Split View at half the width, and
    /// Slide Over, take the dock.
    @Test func theSidebarNeedsAPhonesMeasureBesideIt() {
        #expect(PadLayout.mainLeading == 314)
        for width: CGFloat in [744, 820, 834, 1032, 1180, 1194, 1376] {
            #expect(width >= PadLayout.leastWidth, "\(width) pt keeps the sidebar")
        }
        for width: CGFloat in [320, 375, 507, 683, 694] {
            #expect(width < PadLayout.leastWidth, "\(width) pt takes the dock")
        }
        // The + sits 30 pt in from the main column, which ends the window's
        // margin before the window does (`Pad`: right 30, bottom 28).
        #expect(PadLayout.plusTrailing == 48)
        #expect(PadLayout.plusBottom == 46)
    }

    @Test func largePlaceLabelsUseOnlyTheWidthThePageCanSpare() {
        #expect(PadLayout.sidebarExpansion(in: 1376, placeWidth: 84) == 0)
        #expect(PadLayout.sidebarExpansion(in: 1032, placeWidth: 250) > 0)
        #expect(PadLayout.sidebarExpansion(in: 744, placeWidth: 250) == 744 - PadLayout.leastWidth)
        #expect(PadLayout.sidebarExpansion(in: PadLayout.leastWidth, placeWidth: 250) == 0)
    }

    @Test func theUndoTrayStaysInTheMainColumnDuringInlineEntry() {
        let typing = PadLayout.trayPlace(selectBar: false, screenBar: nil, column: nil, entering: true)
        #expect(typing.trailing == 0)
        #expect(typing.bottom == PadLayout.margin)
        let beside = PadLayout.trayPlace(selectBar: false, screenBar: nil, column: 420, entering: true)
        #expect(beside.trailing == 421)
        #expect(beside.bottom == typing.bottom)
    }

    /// The arrow keys go top to bottom through the rows on show, from the
    /// first (↓) or the last (↑), and stop at the ends; a row that goes
    /// (done, moved, trashed) leaves the keys on the one in its place.
    @Test func theKeysMoveThroughTheRowsOnShow() {
        let keys = PadKeys()
        let a = UUID(), b = UUID(), c = UUID()
        keys.report(c, frame: CGRect(x: 0, y: 300, width: 400, height: 52))
        keys.report(a, frame: CGRect(x: 0, y: 100, width: 400, height: 52))
        keys.report(b, frame: CGRect(x: 0, y: 200, width: 400, height: 52))
        #expect(keys.rows == [a, b, c])

        keys.move(1)
        #expect(keys.taskID == a)
        keys.move(-1)
        #expect(keys.taskID == a)
        keys.move(1)
        keys.move(1)
        keys.move(1)
        #expect(keys.taskID == c)
        keys.clear()
        keys.move(-1)
        #expect(keys.taskID == c)

        keys.move(-1)
        #expect(keys.taskID == b)
        keys.report(b, frame: nil)
        #expect(keys.taskID == c, "The row taking its place")
        keys.report(c, frame: nil)
        #expect(keys.taskID == a, "The last row left")
        // A row not drawn (no size) isn't one to stop on.
        keys.report(b, frame: .zero)
        #expect(keys.rows == [a])
    }

    /// A lazy page orders its rows from its data: the keys reach rows not
    /// drawn yet, scroll to each by the page's own ID, and stay on a row
    /// that scrolls away; one that leaves the page gives way to the next.
    @Test func theKeysFollowALazyPagesOrder() {
        let keys = PadKeys()
        let page = UUID()
        let a = UUID(), b = UUID(), c = UUID()
        keys.report(a, frame: CGRect(x: 0, y: 100, width: 400, height: 44))
        keys.setOrder([PadRowEntry(task: a, scrollID: "row-a"), PadRowEntry(task: b, scrollID: "row-b"),
                       PadRowEntry(task: c, scrollID: "row-c")], for: page)
        #expect(keys.rows == [a, b, c])
        keys.move(1)
        keys.move(1)
        #expect(keys.taskID == b)
        #expect(keys.revealID == AnyHashable("row-b"))
        #expect(keys.focusedRow == b, "A row not drawn yet is still the keys'")
        keys.report(b, frame: CGRect(x: 0, y: 900, width: 400, height: 44))
        keys.report(b, frame: nil)
        #expect(keys.taskID == b, "Scrolled away, it stays the keys'")

        keys.setOrder([PadRowEntry(task: a, scrollID: "row-a"), PadRowEntry(task: c, scrollID: "row-c")], for: page)
        #expect(keys.taskID == c, "The row in its place")
        keys.setOrder(nil, for: page)
        #expect(keys.rows == [a], "Gone, the rows drawn")
    }

    /// The keys are the page's while no field has the keyboard, however the
    /// fields hand it between them.
    @Test func editingTracksEachField() {
        let keys = PadKeys()
        let first = NSObject(), second = NSObject()
        keys.editing(first, began: true)
        keys.editing(second, began: true)
        keys.editing(first, began: false)
        #expect(keys.isEditingText, "The second field still has it")
        keys.editing(second, began: false)
        #expect(!keys.isEditingText)
    }

    /// The window takes the Task keys only while nothing else could want
    /// them: no sheet, cover or Select's bar, nothing presented, no menu, no
    /// focused item, no VoiceOver, no field typing; and a row's keys only on
    /// a row. Only the arrows go ahead of the system's own uses.
    @Test func theKeyCatcherStandsBackForAnythingElse() {
        typealias Key = PadKeyGate.Key
        #expect(PadKeyGate.isAvailable(sheetUp: false, coverUp: false, selecting: false))
        for (sheet, cover, selecting) in [(true, false, false), (false, true, false), (false, false, true)] {
            #expect(!PadKeyGate.isAvailable(sheetUp: sheet, coverUp: cover, selecting: selecting))
        }
        let free = PadKeyGate(isAvailable: true, hasRow: true)
        #expect(free.isInCharge)
        #expect(free.keys == [Key.down, .up, .newTask, .complete, .flag, .open, .trash, .clear], "No D until it opens something")
        var others: [PadKeyGate] = []
        for path in [\PadKeyGate.isPresenting, \.isMenuOpen, \.isFocusing, \.isVoiceOverRunning, \.isTyping] {
            var gate = free
            gate[keyPath: path] = true
            others.append(gate)
        }
        others.append(PadKeyGate(isAvailable: false, hasRow: true))
        for gate in others {
            #expect(!gate.isInCharge)
            #expect(gate.keys.isEmpty, "\(gate) takes no key")
        }
        #expect(PadKeyGate(isAvailable: true).keys == [Key.down, .up, .newTask], "New task works even without a row")
        #expect(PadKeyGate(isAvailable: true, hasRow: true, canChangeDate: true).keys.contains(.changeDate))
        #expect(Key.allCases.filter(PadKeyGate.wantsPriority) == [.down, .up])
    }

    /// Rows dropped on a list move there, on Today or a day are dated it,
    /// with Undo; a drop that changes nothing does nothing, and Calendar's
    /// row takes none itself.
    @Test func droppingRowsMovesOrDatesThem() throws {
        let phone = try TestPhone(seeded: true)
        let piranesi = try #require(phone.task("Start Piranesi"))
        let tap = try #require(phone.task("Fix the dripping bathroom tap"))
        let home = try #require(phone.list("Home"))
        let env = phone.env
        let calendar = env.settings.calendar
        let today = calendar.startOfDay(for: env.now)

        #expect(PadDrop.drop([piranesi.id], on: .list(home.id), env: env))
        #expect(piranesi.listID == home.id)
        #expect(env.tray.message?.actionTitle == "Undo")
        #expect(!PadDrop.drop([piranesi.id], on: .list(home.id), env: env), "Already there")

        #expect(PadDrop.drop([tap.id], on: .today, env: env))
        #expect(tap.dueDate.map { calendar.isDate($0, inSameDayAs: today) } == true)
        #expect(!PadDrop.drop([tap.id], on: .today, env: env), "Already today's")

        let saturday = try #require(calendar.date(byAdding: .day, value: 3, to: today))
        #expect(PadDrop.drop([tap.id, piranesi.id], on: .day(saturday), env: env))
        #expect(tap.dueDate.map { calendar.isDate($0, inSameDayAs: saturday) } == true)
        #expect(piranesi.dueDate.map { calendar.isDate($0, inSameDayAs: saturday) } == true)

        #expect(!PadDrop.drop([tap.id], on: .calendar, env: env))
        #expect(PadDrop.changing([tap, piranesi], to: .calendar, today: today, calendar: calendar).isEmpty)
    }

    /// The window's own checks fail closed: an unknown window, or one that
    /// isn't key, is covered; a menu counts only where it can be seen, not
    /// under a hidden or clear view.
    @Test func theWindowChecksFailClosed() {
        #expect(PadWindowState.isPresenting(in: nil))
        #expect(PadWindowState.isMenuOpen(in: nil))
        #expect(PadWindowState.isCovered(nil))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        #expect(PadWindowState.isPresenting(in: window), "A window that isn't key is covered")
        // On show, as a menu's window would be.
        window.isHidden = false

        let hidden = UIView()
        hidden.isHidden = true
        hidden.addSubview(FakeContextMenuView())
        window.addSubview(hidden)
        #expect(!PadWindowState.isMenuOpen(in: window), "A menu under a hidden view isn't open")
        let clear = UIView()
        clear.alpha = 0
        clear.addSubview(FakeContextMenuView())
        window.addSubview(clear)
        #expect(!PadWindowState.isMenuOpen(in: window), "Nor under a clear one")
        window.addSubview(FakeContextMenuView())
        #expect(PadWindowState.isMenuOpen(in: window))
    }

    /// Only a key window at the normal level is the app's: an overlay
    /// window that takes the keys leaves none, which counts as covered.
    @Test func onlyTheAppsOwnWindowIsItsKeyWindow() {
        #expect(PadWindowState.isAppKeyWindow(isKey: true, level: .normal))
        #expect(!PadWindowState.isAppKeyWindow(isKey: false, level: .normal))
        #expect(!PadWindowState.isAppKeyWindow(isKey: true, level: .alert))
        #expect(!PadWindowState.isAppKeyWindow(isKey: true, level: .statusBar))
    }

    /// The catcher's word that the window is covered is taken back as it
    /// leaves its window, so the shell's keys never stay off.
    @Test func theCatcherUncoversAsItLeaves() {
        let catcher = PadKeyCatcherView()
        var said: [Bool] = []
        catcher.covered = { said.append($0) }
        catcher.report(covered: true)
        catcher.report(covered: true)
        #expect(said == [true], "Said once, as it changes")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.addSubview(catcher)
        catcher.removeFromSuperview()
        #expect(said == [true, false])
    }
}

/// Stands in for UIKit's menu container, by its name.
private final class FakeContextMenuView: UIView {}
