//
//  HandoffNotifications.swift
//  openlist
//

import SwiftUI
import UserNotifications
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Foreground updates are transient. The badge in Handoffs always reflects
/// the actual queue, even when notifications are off or Focus hides banners.
extension ChatGPTConnection {
    var alertsEnabled: Bool { active?.handoffAlerts == true }

    func setAlerts(_ enable: Bool) async {
        guard let owner = active?.id, connected else { return }
        if enable, ReviewSession.identifier == nil {
            let service = NotificationService.shared
            let status = await service.authorizationStatus()
            let allowed: Bool
            switch status {
            case .authorized, .provisional: allowed = true
            case .notDetermined: allowed = await service.requestAuthorization()
            default: allowed = false
            }
            guard owner == active?.id, connected else { return }
            if !allowed {
                notice = "Allow notifications for Openlist in system settings. Handoffs will still show updates here."
                return
            }
        }
        notice = nil
        if updateWorkspaceAccount({ $0.handoffAlerts = enable }), !enable {
            for job in handoffs.values { onWithdraw?(job.id) }
        }
    }

    /// Keep the title, notes, answers, and agent output off the Lock Screen.
    /// The ID resolves to an open handoff in this account or to nothing.
    func wireNotices(delegate: NotificationDelegate, onOpen: @escaping (UUID) -> Void) {
        delegate.onHandoffResponse = { [weak self] id in
            guard let self, showsHandoffs,
                  let job = handoffs.values.first(where: { $0.id == id }) else { return }
            onOpen(job.request.taskID)
        }
        onAttention = { [weak self] job in
            guard let self, showsHandoffs else { return }
            let message: String
            switch job.state {
            case .running: return
            case .result: message = "A result is ready to review"
            case .questions: message = "Your dot has a question"
            case .failed: message = "A handoff needs attention"
            }
            if Self.isFrontmost {
                if visibleTaskID != job.request.taskID, !viewingHandoffs {
                    announce(message, taskID: job.request.taskID)
                }
                return
            }
            guard alertsEnabled, ReviewSession.identifier == nil, Bundle.main.bundleIdentifier != nil else { return }
            Task { [weak self] in
                guard let self, alertsEnabled, handoffs[job.request.taskID]?.id == job.id else { return }
                let content = UNMutableNotificationContent()
                content.title = "Openlist · Handoffs"
                content.body = message
                content.threadIdentifier = "openlist.handoffs"
                content.userInfo = ["handoffID": job.id.uuidString]
                let request = UNNotificationRequest(identifier: "handoff." + job.id.uuidString, content: content, trigger: nil)
                do {
                    try await UNUserNotificationCenter.current().add(request)
                    if !alertsEnabled || handoffs[job.request.taskID]?.id != job.id { onWithdraw?(job.id) }
                } catch {
                    notice = "Openlist couldn’t show an alert. Check Handoffs for updates."
                }
            }
        }
        onWithdraw = { [weak self] id in
            if let self, let taskID = banner?.taskID, handoffs[taskID]?.id != id { banner = nil }
            guard ReviewSession.identifier == nil, Bundle.main.bundleIdentifier != nil else { return }
            let tokens = ["handoff." + id.uuidString]
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: tokens)
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: tokens)
        }
        onSuggestion = { [weak self] brief in
            guard let self, Self.isFrontmost, !viewingHandoffs, visibleTaskID == nil else { return }
            announce(brief.missing.isEmpty ? "A handoff is ready to send" : "A suggestion needs a few details",
                     taskID: brief.taskID)
        }
    }

    private static var isFrontmost: Bool {
        #if os(macOS)
        NSApp?.isActive == true
        #else
        UIApplication.shared.applicationState == .active
        #endif
    }

    private func announce(_ message: String, taskID: UUID) {
        if let prior = banner, prior.taskID != taskID {
            banner = Banner(text: "Updates in Handoffs", taskID: nil)
        } else {
            banner = Banner(text: message, taskID: taskID)
        }
    }
}

struct HandoffBanner: View {
    let connection: ChatGPTConnection
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let banner = connection.banner, connection.showsHandoffs, !connection.viewingHandoffs {
            HStack(spacing: 6) {
                Button {
                    connection.revealTaskID = banner.taskID
                    connection.banner = nil
                    open()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "tray.2.fill")
                        Text(banner.text).multilineTextAlignment(.leading)
                        Image(systemName: "chevron.forward").font(HandoffStyle.meta)
                    }
                    .font(HandoffStyle.label)
                    .padding(.leading, 14)
                    .frame(minHeight: HandoffStyle.hit)
                    .contentShape(.rect)
                }
                .handoffPress()
                .accessibilityHint("Opens Handoffs")
                .accessibilityIdentifier("handoffs.update")
                Button {
                    connection.banner = nil
                } label: {
                    Image(systemName: "xmark").font(HandoffStyle.meta).handoffTarget()
                }
                .handoffPress()
                .accessibilityLabel("Dismiss update")
            }
            .foregroundStyle(HandoffStyle.ink)
            .padding(4)
            .background(HandoffStyle.paper, in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(HandoffStyle.edge) }
            .shadow(color: .black.opacity(0.1), radius: 12, y: 4)
            .padding(14)
            .transition(.opacity)
            .task(id: banner.id) {
                AccessibilityNotification.Announcement(banner.text).post()
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, connection.banner?.id == banner.id else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { connection.banner = nil }
            }
        }
    }
}
