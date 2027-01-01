//
//  ListsFindPartsTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

/// What Lists' cards, a list's progress and Find's grouped results say:
/// a list's figures and its card's line, the
/// lists Find's words name, and the passage of a note a match came from.
@MainActor
struct ListsFindPartsTests {
    private func library(_ phone: TestPhone) throws -> NextLibrary {
        let task = BlockKind.task.rawValue
        let tasks = try phone.container.mainContext.fetch(FetchDescriptor<Block>(
            predicate: #Predicate { $0.trashID == nil && $0.kindRaw == task }))
        return NextLibrary(lists: phone.store.allLists(includeArchived: true), sections: phone.store.allSections(),
                           labels: phone.store.allLabels(), tasks: tasks)
    }

    // MARK: Lists

    @Test func openTasksKeepListAndOutlineOrderWithoutUnfoldingAnything() throws {
        let phone = try TestPhone()
        let garden = phone.store.createList(title: "Garden")
        let home = phone.store.createList(title: "Home")
        let bulbs = phone.store.createList(title: "Bulbs")
        bulbs.parentListID = garden.id
        let plant = Block(kind: .task, text: "Plant", listID: garden.id, sortIndex: 1)
        plant.isCollapsed = true
        let step = Block(kind: .task, text: "Dig", listID: garden.id, sortIndex: 3)
        step.parentID = plant.id
        let water = Block(kind: .task, text: "Water", listID: garden.id, sortIndex: 2)
        let buy = Block(kind: .task, text: "Buy bulbs", listID: bulbs.id)
        let clean = Block(kind: .task, text: "Clean", listID: home.id)
        let blocks = [buy, water, clean, step, plant]
        for block in blocks { phone.container.mainContext.insert(block) }
        try phone.container.mainContext.save()

        let groups = try library(phone).openTaskGroups(blocks: blocks)
        #expect(groups.map(\.id) == [garden.id, bulbs.id, home.id])
        let taskIDs = groups.map { $0.tasks.map(\.id) }
        let expected: [[UUID]] = [[plant.id, step.id, water.id], [buy.id], [clean.id]]
        #expect(taskIDs == expected)
        #expect(plant.isCollapsed && step.parentID == plant.id && bulbs.parentListID == garden.id)
    }

    @Test func openTaskGroupsSkipEmptyDoneArchivedTrashedAndInboxItems() throws {
        let phone = try TestPhone()
        let inbox = try #require(phone.store.inboxList())
        let parent = phone.store.createList(title: "Home")
        let child = phone.store.createList(title: "Books")
        child.parentListID = parent.id
        let book = Block(kind: .task, text: "Read", listID: child.id)
        let done = Block(kind: .task, text: "Done", listID: parent.id)
        done.isCompleted = true
        let trashed = Block(kind: .task, text: "Trashed", listID: parent.id)
        trashed.trashID = UUID()
        let blocks = [book, done, trashed, Block(kind: .paragraph, text: "Notes", listID: parent.id),
                      Block(kind: .task, text: "Unfiled", listID: inbox.id)]
        for block in blocks { phone.container.mainContext.insert(block) }
        try phone.container.mainContext.save()

        let groups = try library(phone).openTaskGroups(blocks: blocks)
        #expect(groups.map(\.id) == [child.id], "An empty parent doesn't hide a child list")
        #expect(groups.flatMap(\.tasks).map(\.id) == [book.id])
        parent.isArchived = true
        try phone.container.mainContext.save()
        let archived = try library(phone).openTaskGroups(blocks: blocks)
        #expect(archived.isEmpty, "The child inherits its parent's archive")
    }

    @Test func aListsFiguresCountItsOpenLateAndDoneTasks() throws {
        let phone = try TestPhone(seeded: true)
        let lib = try library(phone)
        let calendar = phone.env.settings.calendar
        let kyoto = lib.figures(for: try #require(phone.list("Weekend in Kyoto")), now: phone.env.now, calendar: calendar)
        #expect(kyoto.open == 7)
        #expect(kyoto.late == 1, "The Nishiki market tour, two days late")
        #expect(kyoto.total > kyoto.open, "Its done tasks count towards the whole")

        let garden = lib.figures(for: phone.store.createList(title: "Garden"), now: phone.env.now, calendar: calendar)
        #expect(garden == ListFigures())
    }

    // MARK: Find

    @Test func findNamesTheListsThatHoldEveryWord() throws {
        // The phone holds the store its lists live in: keep it for the test.
        let phone = try TestPhone(seeded: true)
        let lib = try library(phone)
        #expect(FindScreen.lists(matching: ["plan"], in: lib).map(\.displayTitle) == ["Q3 planning"])
        #expect(FindScreen.lists(matching: ["KYOTO", "weekend"], in: lib).map(\.displayTitle) == ["Weekend in Kyoto"])
        #expect(FindScreen.lists(matching: ["kyoto", "home"], in: lib).isEmpty)
        #expect(FindScreen.lists(matching: [], in: lib).isEmpty, "Chips alone name no list")
    }

    @Test func aNoteMatchShowsThePassageAroundIt() throws {
        let note = "Keep it to three objectives. Pull last quarter’s numbers from the board deck."
        #expect(OLMatchHighlight.snippet(of: note, words: ["numbers"], radius: 12) == "…quarter’s numbers from the…")
        #expect(OLMatchHighlight.snippet(of: note, words: ["keep"], radius: 12) == "Keep it to three…")
        #expect(OLMatchHighlight.snippet(of: note, words: ["zebra"]) == nil)

        let phone = try TestPhone(seeded: true)
        let okrs = try #require(phone.task("Draft Q3 OKRs"))
        #expect(PhoneTaskRow.noteMatch(for: okrs, words: ["board"])?.contains("board") == true)
        #expect(PhoneTaskRow.noteMatch(for: okrs, words: ["okrs"]) == nil, "Its title already holds the word")
        #expect(PhoneTaskRow.noteMatch(for: okrs, words: []) == nil)
    }

    @Test func resultsInOneListAreHeadedByIt() throws {
        let phone = try TestPhone(seeded: true)
        let lib = try library(phone)
        let kyoto = try #require(phone.list("Weekend in Kyoto"))
        let inKyoto = lib.open.filter { $0.listID == kyoto.id }
        #expect(FindScreen.sharedList(of: inKyoto, in: lib)?.id == kyoto.id)
        let okrs = try #require(phone.task("Draft Q3 OKRs"))
        #expect(FindScreen.sharedList(of: inKyoto + [okrs], in: lib) == nil, "Two lists: each row names its own")
        #expect(FindScreen.sharedList(of: [], in: lib) == nil)
        #expect(FindScreen.resultsTitle(count: 4, list: "Weekend in Kyoto") == "4 tasks in Weekend in Kyoto")
        #expect(FindScreen.resultsTitle(count: 1, list: nil) == "1 task")
    }

    @Test func matchesAreLitWhereverTheyOccur() {
        let lit = OLMatchHighlight.attributed("Plan the planters", words: ["plan"])
        let strong = lit.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(lit[$0.range].characters) }
        #expect(strong == ["Plan", "plan"])
    }
}
