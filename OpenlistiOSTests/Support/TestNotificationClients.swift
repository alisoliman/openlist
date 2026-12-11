//
//  TestNotificationClients.swift
//  OpenlistiOSTests
//

import Foundation
@testable import OpenlistiOS

/// The OS's pending reminders, in memory: what a test reads back once the
/// app says its notifications are settled.
@MainActor
final class TestReminderClient: ReminderNotificationClient {
    var requests: [UUID: ReminderIntent] = [:]
    func authorization() async throws -> ReminderAuthorization { .authorized }
    func requestAuthorization() async throws -> Bool { true }
    func pending() async throws -> [ReminderIntent] {
        // As the OS answers: after a moment, so a caller that doesn't wait misses it.
        await Task.yield()
        return Array(requests.values)
    }
    func deliveredIDs() async -> Set<UUID> { [] }
    func add(_ intent: ReminderIntent) async throws {
        await Task.yield()
        requests[intent.id] = intent
    }
    func remove(_ ids: Set<UUID>) { for id in ids { requests[id] = nil } }
}

/// The OS's pending deadline notices, in memory.
@MainActor
final class TestDeadlineClient: DeadlineNoticeClient {
    var notices: [String: DeadlineNotice] = [:]
    func isAuthorized() async -> Bool { true }
    func pending() async -> [DeadlineNotice] {
        await Task.yield()
        return Array(notices.values)
    }
    func delivered() async -> [String] { [] }
    func add(_ notice: DeadlineNotice) async throws {
        await Task.yield()
        notices[notice.identifier] = notice
    }
    func removePending(_ identifiers: [String]) { for id in identifiers { notices[id] = nil } }
    func removeDelivered(_ identifiers: [String]) {}
}
