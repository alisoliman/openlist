//
//  FixtureTests.swift
//  OpenlistiOSTests
//

import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

@MainActor
struct FixtureTests {
    /// The Mac's review sample (`SampleData`) is this library: the same
    /// lists, glyphs and colours, so both apps' captures show one library.
    @Test func macSampleHasTheFixturesListsInTheirColours() throws {
        let phone = try TestPhone(seeded: true)
        let mac = try TestLibrary()
        SampleData.seed(into: mac.store, now: TestClock.mockupNow)
        func lists(_ store: Store) -> [String] {
            store.allLists().filter { !$0.isSystemInbox }.map { "\($0.icon) \($0.title) \($0.accent.rawValue)" }
        }
        #expect(!lists(phone.store).isEmpty)
        #expect(lists(mac.store) == lists(phone.store))
        func labels(_ store: Store) -> [String] { store.allLabels().map { "\($0.name) \($0.accent.rawValue)" }.sorted() }
        #expect(labels(mac.store) == labels(phone.store))
    }
}
