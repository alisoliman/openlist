#if DEBUG
import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

@MainActor
struct ListDocumentFixtureTests {
    @Test func anExplicitFlagCannotSeedOutsideAReviewSession() throws {
        let library = try TestLibrary()
        let before = try contentIDs(in: library)

        ListDocumentFixture.seedIfRequested(into: library.store, reviewSession: nil,
                                            environment: ["OpenlistDocumentFixture": "1"])

        let after = try contentIDs(in: library)
        #expect(after.lists == before.lists)
        #expect(after.blocks == before.blocks)
    }

    @Test func aReviewSessionRequiresTheExactExplicitFlag() throws {
        let library = try TestLibrary()
        let before = try contentIDs(in: library)
        let environments: [[String: String]] = [[:], ["OpenlistDocumentFixture": "0"], ["OpenlistDocumentFixture": "true"]]

        for environment in environments {
            ListDocumentFixture.seedIfRequested(into: library.store, reviewSession: "document-gate-tests",
                                                environment: environment)

            let after = try contentIDs(in: library)
            #expect(after.lists == before.lists)
            #expect(after.blocks == before.blocks)
        }
    }

    @Test func anExplicitReviewRequestPersistsTheExamples() throws {
        let library = try TestLibrary()
        let before = try contentIDs(in: library)

        ListDocumentFixture.seedIfRequested(into: library.store, reviewSession: "document-fixture-tests",
                                            environment: ["OpenlistDocumentFixture": "1"])

        // A separate context must see the opt-in write. The document UI
        // tests exercise the seeded sections, tasks and prose.
        let reader = ModelContext(library.container)
        #expect(try reader.fetchCount(FetchDescriptor<Block>()) > before.blocks.count)
        #expect(try reader.fetchCount(FetchDescriptor<TaskList>()) > before.lists.count)
    }

    private func contentIDs(in library: TestLibrary) throws -> (lists: Set<UUID>, blocks: Set<UUID>) {
        let context = library.container.mainContext
        return (Set(try context.fetch(FetchDescriptor<TaskList>()).map(\.id)),
                Set(try context.fetch(FetchDescriptor<Block>()).map(\.id)))
    }
}
#endif
