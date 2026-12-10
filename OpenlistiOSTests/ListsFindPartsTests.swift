//
//  ListsFindPartsTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

/// What Lists' cards, a list's progress and Find's grouped results say
/// (docs/design/ios-taste/C.md): a list's figures and its card's line, the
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

    // MARK: List figures

    @Test func aListsFiguresCountItsOpenLateAndDoneTasks() throws {
        let phone = try TestPhone(seeded: true)
        let lib = try library(phone)
        let calendar = phone.env.settings.calendar
        let kyoto = lib.figures(for: try #require(phone.list("Weekend in Kyoto")), now: phone.env.now, calendar: calendar)
        #expect(kyoto.open == lib.openCount(in: try #require(phone.list("Weekend in Kyoto")).id))
        #expect(kyoto.open == 7)
        #expect(kyoto.late == 1, "The Nishiki market tour, two days late")
        #expect(kyoto.total > kyoto.open, "Its done tasks count towards the whole")
        #expect(kyoto.note(now: phone.env.now, calendar: calendar) == OLListNote(text: "1 late", tone: .late))

        let garden = lib.figures(for: phone.store.createList(title: "Garden"), now: phone.env.now, calendar: calendar)
        #expect(garden == ListFigures())
        #expect(garden.note(now: phone.env.now, calendar: calendar).text == "Empty")
    }

    @Test func aCardsLineNamesTheMostPressingFact() {
        let now = TestClock.mockupNow
        let calendar = Calendar(identifier: .gregorian)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
        #expect(ListFigures(open: 3, total: 4, late: 2, nextDue: tomorrow).note(now: now, calendar: calendar)
            == OLListNote(text: "2 late", tone: .late), "Late wins over what's next")
        #expect(ListFigures(open: 3, total: 4, nextDue: tomorrow).note(now: now, calendar: calendar).text
            == "Next due \(CompactText.day(tomorrow, now: now, calendar: calendar))")
        #expect(ListFigures(open: 0, total: 2).note(now: now, calendar: calendar) == OLListNote(text: "All done", tone: .done))
        #expect(ListFigures().note(now: now, calendar: calendar).text == "Empty")
        #expect(ListFigures(open: 2, total: 2).note(now: now, calendar: calendar) == OLListNote(text: "Nothing due"),
                "Every card has its line, so the shelf's cards line up")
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

    // MARK: The shelf

    @Test func theShelfFillsItsRows() {
        let shelf = OLShelfGrid(spacing: 10)
        // An iPad's column (about 720 pt) fits four; six cards take three and three.
        let pad = shelf.plan(cards: 6, hasFiller: true, width: 720)
        #expect(pad.columns == 3 && pad.rows == 2)
        #expect(pad.fillerRow == 2 && pad.fillerSpan == 3, "A full shelf puts the labels in a row of their own")
        // Five cards in three columns leave one slot, which the labels take.
        let five = shelf.plan(cards: 5, hasFiller: true, width: 720)
        #expect(five.columns == 3 && five.rows == 2)
        #expect(five.fillerRow == 1 && five.fillerColumn == 2 && five.fillerSpan == 1)
        // A phone's two columns.
        let phone = shelf.plan(cards: 6, hasFiller: false, width: 370)
        #expect(phone.columns == 2 && phone.rows == 3 && phone.fillerRow == nil)
        let single = OLShelfGrid(spacing: 10, single: true).plan(cards: 3, hasFiller: true, width: 720)
        #expect(single.columns == 1 && single.rows == 3 && single.fillerRow == 3)
    }

    @Test func matchesAreLitWhereverTheyOccur() {
        let lit = OLMatchHighlight.attributed("Plan the planters", words: ["plan"])
        let strong = lit.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(lit[$0.range].characters) }
        #expect(strong == ["Plan", "plan"])
    }
}
