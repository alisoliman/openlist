//
//  PhoneActionsTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import Testing
import UIKit
@testable import OpenlistiOS

/// The completion dwell, the tray and its Undo, as the Mac's Workbench has them.
@MainActor
struct PhoneActionsTests {
    @Test func aTickDwellsThenIsWritten() async throws {
        let phone = try TestPhone(seeded: true)
        phone.env.settings.undoDwellSeconds = 2
        let task = try #require(phone.task("Start Piranesi"))
        let ticked = ContinuousClock.now
        phone.env.actions.toggle(task)
        #expect(phone.env.actions.isClosing(task.id))
        #expect(!task.isCompleted)
        #expect(phone.env.tray.message?.text == "Completed “Start Piranesi”")
        #expect(phone.env.tray.message?.actionTitle == "Undo")

        // However late a loaded runner ends it, the dwell is never shorter
        // than the two seconds set.
        await phone.env.actions.dwellEnded(for: task.id)
        #expect(ContinuousClock.now - ticked >= .seconds(2))
        #expect(task.isCompleted)
        #expect(!phone.env.actions.isClosing(task.id))
        #expect(!phone.store.completionRecords(taskID: task.id).isEmpty)
    }

    /// Undo inside the window writes nothing, so no other device sees a
    /// completion and its undo.
    @Test func undoInTheDwellWritesNothing() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.toggle(task)
        phone.env.tray.performAction()
        #expect(!phone.env.actions.isClosing(task.id))
        phone.env.actions.settleAll()
        #expect(!task.isCompleted)
        #expect(phone.store.completionRecords(taskID: task.id).isEmpty)
    }

    /// Ticking a dwelling row again takes it back, as its Undo would.
    @Test func tickingADwellingRowTakesItBack() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.toggle(task)
        phone.env.actions.toggle(task)
        #expect(!phone.env.actions.isClosing(task.id))
        #expect(phone.env.tray.message == nil)
        phone.env.actions.settleAll()
        #expect(!task.isCompleted)
    }

    /// Tonight plans a task for this evening through the model
    /// (`Block.isEvening`): today, no time of its own, in Today's Tonight;
    /// Undo takes it back.
    @Test func tonightPlansATaskThisEvening() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        let calendar = phone.env.settings.calendar
        phone.env.actions.scheduleTonight([task])
        #expect(task.isEvening && !task.includesTime)
        #expect(task.dueDate.map { calendar.isDate($0, inSameDayAs: phone.env.now) } == true)
        #expect(phone.env.tray.message?.text == "“Start Piranesi” planned for tonight")
        let agenda = TodayAgenda(tasks: [task], now: phone.env.now, calendar: calendar)
        #expect(agenda.tonight.map(\.id) == [task.id] && agenda.due.isEmpty)
        phone.env.tray.performAction()
        #expect(!task.isEvening && task.dueDate == nil)
    }

    /// The flag: on, off, and an old priority cleared with it.
    @Test func flaggingSetsAndClearsTheOneFlag() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.setFlagged(true, for: [task])
        #expect(task.isFlagged && task.isStarred)
        #expect(phone.env.tray.message?.text == "Flagged “Start Piranesi”")
        task.priorityRaw = TaskPriority.high.rawValue
        phone.env.actions.setFlagged(false, for: [task])
        #expect(!task.isFlagged && task.priorityRaw == TaskPriority.none.rawValue)
    }

    @Test func undoAfterTheWriteRestoresTheTask() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.complete([task])
        phone.env.actions.settle(task.id)
        #expect(task.isCompleted)
        phone.env.tray.performAction()
        #expect(!task.isCompleted)
    }

    /// A repeat rolls forward at once; Undo brings its date back.
    @Test func aRepeatRollsForwardAtOnce() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Ask Mika to water the planters"))
        let due = try #require(task.dueDate)
        phone.env.actions.complete([task])
        #expect(!phone.env.actions.isClosing(task.id))
        #expect(try #require(task.dueDate) > due)
        phone.env.tray.performAction()
        #expect(task.dueDate == due)
    }

    @Test func trashHasUndo() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        #expect(phone.env.actions.trash([task]))
        #expect(task.trashID != nil)
        #expect(phone.env.tray.message?.text == "Moved “Start Piranesi” to Trash")
        phone.env.tray.performAction()
        #expect(task.trashID == nil)
        #expect(phone.store.block(id: task.id) != nil)
    }

    @Test func moveHasUndo() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        let reading = try #require(phone.list("Reading"))
        let home = try #require(phone.list("Home"))
        #expect(phone.env.actions.move([task], to: home))
        #expect(task.listID == home.id)
        #expect(phone.env.tray.message?.text == "Moved “Start Piranesi” to Home")
        phone.env.tray.performAction()
        #expect(task.listID == reading.id)
    }

    /// Trash's Restore: "Restored to Home", and Undo sends it back as it was,
    /// deleted three days ago rather than just now.
    @Test func restoreHasUndo() throws {
        let phone = try TestPhone(seeded: true)
        let ramen = try #require(try phone.store.trashEntries().first { $0.title == "Try the new ramen place" })
        let deletedAt = try #require(ramen.metadata?.deletedAt)
        #expect(phone.env.actions.restore([ramen.id]))
        #expect(phone.store.block(id: ramen.id) != nil)
        #expect(phone.env.tray.message?.text == "Restored to Home")
        phone.env.tray.performAction()
        #expect(phone.store.block(id: ramen.id) == nil)
        let back = try #require(try phone.store.trashEntries().first { $0.id == ramen.id })
        #expect(back.metadata?.deletedAt == deletedAt)
    }

    @Test func fieldEditsUndoOnlyTheirFields() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.edit([task], "Starred “Start Piranesi”") { $0.isStarred = true }
        #expect(task.isStarred)
        phone.store.setPriority(.high, for: task)
        phone.env.tray.performAction()
        #expect(!task.isStarred)
        #expect(task.priority == .high)
    }

    /// Icon & colour: each pick is one step, whose Undo puts back only its own
    /// change, and a pick the list already has is none. A symbol is one of
    /// the ten, said by its name; the ring is said as the ring.
    @Test func appearanceHasUndo() throws {
        let phone = try TestPhone(seeded: true)
        let kyoto = try #require(phone.list("Weekend in Kyoto"))
        #expect(OLListSymbol(icon: kyoto.icon) == nil, "An emoji wears the ring")
        phone.env.actions.setAppearance(icon: OLListSymbol.bolt.systemName, for: kyoto)
        #expect(kyoto.icon == "bolt")
        #expect(OLListSymbol(icon: kyoto.icon) == .bolt)
        #expect(phone.env.tray.message?.text == "Icon changed to Bolt")
        phone.env.tray.performAction()
        #expect(kyoto.icon == "🗻")

        phone.env.actions.setAppearance(icon: OLListSymbol.code.systemName, for: kyoto)
        phone.env.actions.setAppearance(accent: .teal, for: kyoto)
        #expect(kyoto.accent == .teal)
        #expect(phone.env.tray.message?.text == "Colour changed to Teal")
        phone.env.tray.performAction()
        #expect(kyoto.accent == .violet)
        #expect(OLListSymbol(icon: kyoto.icon) == .code)

        phone.env.actions.setAppearance(icon: OLListSymbol.code.systemName, accent: .violet, for: kyoto)
        #expect(phone.env.tray.message == nil, "A pick it already has is none")

        phone.env.actions.setAppearance(icon: OLListSymbol.ring, for: kyoto)
        #expect(OLListSymbol(icon: kyoto.icon) == nil)
        #expect(phone.env.tray.message?.text == "Icon changed to the ring")
    }

    /// The ten symbols are real SF Symbols and are told apart from emoji.
    @Test func theTenListSymbolsAreSymbols() {
        #expect(OLListSymbol.allCases.count == 10)
        for symbol in OLListSymbol.allCases {
            #expect(UIImage(systemName: symbol.systemName) != nil, "\(symbol.systemName)")
            #expect(ListIcon.isSymbolName(symbol.systemName), "\(symbol.systemName)")
        }
    }

    @Test func aWidgetTickSettlesAtOnce() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.actions.completeFromWidget(task.id, at: TestClock.mockupNow, now: TestClock.mockupNow)
        #expect(task.isCompleted)
        #expect(task.completedAt == TestClock.mockupNow)
    }

    @Test func hapticsFollowTheSetting() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        phone.env.settings.playsHaptics = false
        phone.env.actions.complete([task])
        #expect(phone.env.haptics.lastPlayed == nil)
        phone.env.settings.playsHaptics = true
        phone.env.actions.toggle(task)
        #expect(phone.env.haptics.lastPlayed == .soft)
    }

    @Test func theTrayReplacesItsMessage() {
        let tray = TrayCenter()
        var undone = 0
        let first = tray.show("First") { undone += 1 }
        let second = tray.show("Second", tone: .danger)
        #expect(tray.message?.id == second.id)
        #expect(!tray.isActionAvailable(for: first.id))
        tray.dismiss(first.id)
        #expect(tray.message?.id == second.id)
        tray.performAction()
        #expect(undone == 0)
        #expect(tray.message == nil)
    }
}
