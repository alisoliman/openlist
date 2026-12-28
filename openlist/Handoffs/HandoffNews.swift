//
//  HandoffNews.swift
//  openlist
//

import Foundation
import UserNotifications

/// Keep library IDs, task text, commands, and all agent-supplied strings out
/// of system notifications. The assignment is resolved inside Openlist.
nonisolated struct HandoffNews: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case question, permission, attention, completed
        case ready(Int)
    }

    let id: UUID
    let agent: HandoffAgent
    let kind: Kind

    var title: String {
        switch kind {
        case .question: "\(agent.name) has a question"
        case .permission: "\(agent.name) needs permission"
        case .attention: "\(agent.name) needs your attention"
        case .completed: "\(agent.name) completed a task"
        case .ready(let count) where count > 1: "\(count) tasks are ready to review"
        case .ready: "\(agent.name) is ready for review"
        }
    }

    var body: String {
        switch kind {
        case .question: "Open Agents to reply."
        case .permission: "Open Agents to review the request."
        case .attention: "Open Agents to see what happened."
        case .completed: "Open Agents to see the result."
        case .ready: "Open Agents to check the work."
        }
    }

    var grouped: Bool {
        if case .ready(let count) = kind { return count > 1 }
        return false
    }

    private static func identifier(_ id: UUID) -> String { "handoff.project." + id.uuidString }

    @MainActor func post() {
        guard ReviewSession.identifier == nil, Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.threadIdentifier = "openlist.handoffs"
        content.userInfo = ["projectHandoffID": id.uuidString, "grouped": grouped]
        let request = UNNotificationRequest(identifier: Self.identifier(id), content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    @MainActor static func withdraw(_ ids: [UUID]) {
        guard ReviewSession.identifier == nil, Bundle.main.bundleIdentifier != nil else { return }
        let identifiers = ids.map(identifier)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}
