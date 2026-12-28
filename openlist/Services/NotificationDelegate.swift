//
//  NotificationDelegate.swift
//  openlist
//

import Foundation
import UserNotifications

/// What a task notification's button or click asks for, parsed from the
/// system's response so the apps' handlers see no notification types.
struct TaskNotificationResponse: Equatable {
    enum Kind: Equatable {
        /// A click on it: open the task.
        case open
        case action(TaskNotificationAction)
    }

    let kind: Kind
    let taskID: UUID
    /// The occurrence it was about: a repeating task that has moved on to
    /// its next is left alone.
    let occurrenceID: UUID?
    /// When the reminder went off, whose clock time Tomorrow keeps.
    let remindedAt: Date?

    /// The response a task notification's click or button sends, or nil
    /// for a dismissal or a button this build doesn't know.
    init?(action: String, userInfo: [AnyHashable: Any], deliveredAt: Date) {
        guard let taskID = (userInfo["blockID"] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
        if action == UNNotificationDefaultActionIdentifier {
            kind = .open
        } else if let known = TaskNotificationAction(rawValue: action) {
            kind = .action(known)
        } else {
            return nil
        }
        self.taskID = taskID
        occurrenceID = (userInfo["occurrenceID"] as? String).flatMap(UUID.init(uuidString:))
        remindedAt = (userInfo["remindsAt"] as? Double).map(Date.init(timeIntervalSinceReferenceDate:)) ?? deliveredAt
    }

    init(kind: Kind, taskID: UUID, occurrenceID: UUID?, remindedAt: Date?) {
        self.kind = kind
        self.taskID = taskID
        self.occurrenceID = occurrenceID
        self.remindedAt = remindedAt
    }
}

/// Handles reminders that arrive while the app is running.
///
/// Without a delegate, macOS suppresses a notification whose app is frontmost —
/// so a reminder set for a task you are looking at would never appear — and a
/// click on a delivered one does nothing. This does both jobs: it asks the
/// system to show reminders anyway, and routes a click or a button to the task.
@MainActor
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    /// Handoff alerts carry only an opaque assignment ID and open for review.
    var onHandoffResponse: ((UUID) -> Void)?
    #if os(macOS)
    var onProjectResponse: ((UUID, Bool) -> Void)?
    #endif
    /// A task notification's click or button (a reminder's Done or snooze,
    /// a deadline notice's click), on the main actor; the app has acted by
    /// the time it returns, so a background launch can end.
    var onTaskResponse: ((TaskNotificationResponse) async -> Void)?
    /// Action id, notification identity, task id and occurrence id. The bridge
    /// validates these against the live nudge before performing an action.
    var onCalendarAction: ((String, String, UUID, UUID) -> Void)?

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // Calendar nudges already have an in-app banner. Keep those quiet when
        // Openlist comes forward during delivery, without changing reminders.
        if notification.request.identifier.hasPrefix("handoff.") { return [] }
        if NotificationService.isCalendarCategory(notification.request.content.categoryIdentifier) { return [] }
        // A reminder is worth showing even while Openlist is in front — the
        // point is that you were doing something else.
        return [.banner, .sound, .list]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let content = response.notification.request.content
        let info = content.userInfo
        #if os(macOS)
        if response.notification.request.identifier.hasPrefix("handoff.project.") {
            guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
                  let key = info["projectHandoffID"] as? String, let id = UUID(uuidString: key),
                  response.notification.request.identifier == "handoff.project." + id.uuidString else { return }
            onProjectResponse?(id, info["grouped"] as? Bool == true)
            return
        }
        #endif
        if let key = info["handoffID"] as? String, let id = UUID(uuidString: key),
           response.notification.request.identifier == "handoff." + id.uuidString {
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier { onHandoffResponse?(id) }
            return
        }
        if NotificationService.isCalendarCategory(content.categoryIdentifier) {
            guard ReviewSession.identifier == nil,
                  let id = (info["blockID"] as? String).flatMap(UUID.init(uuidString:)),
                  let occurrenceID = (info["occurrenceID"] as? String).flatMap(UUID.init(uuidString:)) else { return }
            onCalendarAction?(response.actionIdentifier, response.notification.request.identifier, id, occurrenceID)
            return
        }
        guard let parsed = TaskNotificationResponse(action: response.actionIdentifier, userInfo: info,
                                                    deliveredAt: response.notification.date) else { return }
        await onTaskResponse?(parsed)
    }
}
