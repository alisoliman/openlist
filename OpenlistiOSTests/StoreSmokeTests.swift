//
//  StoreSmokeTests.swift
//  OpenlistiOSTests
//

import Foundation
import Testing
@testable import OpenlistiOS

/// The shared Model and Store, compiled into the iPhone app, behave as on the Mac.
@MainActor
struct StoreSmokeTests {
    @Test func createsAListInTheDefaultSection() throws {
        let library = try TestLibrary()
        let list = library.store.createList(title: "Weekend in Kyoto", icon: "⛩️")
        #expect(list.title == "Weekend in Kyoto")
        #expect(list.sectionID == library.store.defaultSection()?.id)
        #expect(library.store.list(id: list.id) === list)
    }

    @Test func usesTheIOSAppGroup() {
        #expect(AppGroup.identifier == "group.solimanali.openlist")
    }

    /// The scheme launches the host app in a review session, so running the
    /// tests never opens this simulator's real library or CloudKit.
    @Test func hostAppRunsInAReviewSession() {
        #expect(ReviewSession.identifier == "HostedTests")
        #expect(ICloudConfiguration.unavailableReason != nil)
    }
}
