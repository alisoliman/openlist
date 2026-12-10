import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

/// Where a task comes from, as Triage's cards say it: its list's whole path.
@MainActor
struct ListsTaskOverviewTests {
    @Test func aNestedListsTaskNamesItsWholePath() {
        let root = TaskList(title: "Projects")
        let child = TaskList(title: "Reading")
        child.parentListID = root.id
        let task = Block(kind: .task, text: "Nested", listID: child.id)
        let library = NextLibrary(lists: [root, child], sections: [], labels: [], tasks: [task])
        #expect(ListsTaskOverview.source(of: task, in: library) == "Projects › Reading")
        let loose = Block(kind: .task, text: "No list")
        #expect(ListsTaskOverview.source(of: loose, in: library) == nil)
    }

    @Test func aMovedTasksSourceFollowsItAndUndoBringsItBack() throws {
        let phone = try TestPhone(seeded: true)
        let task = try #require(phone.task("Start Piranesi"))
        let home = try #require(phone.list("Home"))
        #expect(phone.env.actions.move([task], to: home))
        #expect(ListsTaskOverview.source(of: task, in: try library(phone)) == "Home")
        phone.env.tray.performAction()
        #expect(ListsTaskOverview.source(of: task, in: try library(phone)) == "Reading")
    }

    private func library(_ phone: TestPhone) throws -> NextLibrary {
        let blocks = try phone.container.mainContext.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil }))
        return NextLibrary(lists: phone.store.allLists(includeArchived: true), sections: phone.store.allSections(),
                           labels: phone.store.allLabels(), tasks: blocks.filter(\.isTask))
    }
}
