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

extension NotificationService {
    /// Only a switch the person turned on may ask for system permission.
    func allowHandoffAlerts() async -> Bool {
        guard ReviewSession.identifier == nil else { return true }
        switch await authorizationStatus() {
        case .authorized, .provisional: return true
        case .notDetermined: return await requestAuthorization()
        default: return false
        }
    }
}

/// Foreground updates are transient. The badge in Handoffs always reflects
/// the actual queue, even when notifications are off or Focus hides banners.
extension ChatGPTConnection {
    var alertsEnabled: Bool { draftAccount?.handoffAlerts == true }

    func setAlerts(_ enable: Bool) async {
        guard let owner = draftAccount?.id else { return }
        if enable {
            let allowed = await NotificationService.shared.allowHandoffAlerts()
            guard owner == draftAccount?.id else { return }
            if !allowed {
                notice = "Allow notifications for Openlist in system settings. \(Self.destinationTitle) will still show updates here."
                return
            }
        }
        notice = nil
        if updateWorkspaceAccount({ $0.handoffAlerts = enable }), !enable {
            for job in handoffs.values { onWithdraw?(job.id) }
            for entry in planner.entries.values {
                if let id = entry.brief?.id { onWithdraw?(id) }
            }
        }
    }

    /// Keep the title, notes, answers, and agent output off the Lock Screen.
    /// The ID resolves to an open handoff in this account or to nothing.
    func wireNotices(delegate: NotificationDelegate, inspectedTask: @escaping () -> UUID? = { nil },
                     onOpen: @escaping (UUID) -> Void) {
        delegate.onHandoffResponse = { [weak self] id in
            guard let self else { return }
            let route = { [weak self] in
                guard let self, let taskID = taskForAlert(id) else { return }
                onOpen(taskID)
            }
            if opening { whenOpened = route }
            else { route() }
        }
        onAttention = { [weak self] job in
            guard let self, showsHandoffs else { return }
            let message: String
            switch job.state {
            case .running where job.dot == .retry: message = "Couldn’t reach your dot"
            case .running: return
            case .result: message = "A result is ready to review"
            case .questions: message = "Your dot has a question"
            case .failed: message = "A handoff needs attention"
            }
            // The open inspector has just changed to show this exact result.
            // A different task, or an inactive app, keeps normal delivery.
            if Self.isFrontmost, inspectedTask() == job.request.taskID { return }
            presentUpdate(id: job.id, taskID: job.request.taskID, message: message, inspectedTask: inspectedTask)
        }
        onWithdraw = { id in
            guard ReviewSession.identifier == nil, Bundle.main.bundleIdentifier != nil else { return }
            let tokens = ["handoff." + id.uuidString]
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: tokens)
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: tokens)
        }
        // A proposed draft belongs with its task. Only notify for a reply
        // to something the person actually sent.
    }

    private func presentUpdate(id: UUID, taskID: UUID, message: String, inspectedTask: @escaping () -> UUID?) {
        guard taskForAlert(id) == taskID else { return }
        if Self.isFrontmost {
            if visibleTaskID == nil, !viewingHandoffs {
                announce(message, id: id, taskID: taskID)
            }
            return
        }
        guard alertsEnabled, ReviewSession.identifier == nil, Bundle.main.bundleIdentifier != nil else { return }
        Task { [weak self] in
            guard let self, alertsEnabled, taskForAlert(id) == taskID,
                  handoffs[taskID]?.needsAttention == true else { return }
            let content = UNMutableNotificationContent()
            content.title = "Openlist · \(Self.destinationTitle)"
            content.body = message
            content.threadIdentifier = "openlist.handoffs"
            content.userInfo = ["handoffID": id.uuidString]
            let request = UNNotificationRequest(identifier: "handoff." + id.uuidString, content: content, trigger: nil)
            do {
                try await UNUserNotificationCenter.current().add(request)
                // The app might have reopened on this result while the system queued it.
                if !alertsEnabled || taskForAlert(id) != taskID || handoffs[taskID]?.needsAttention != true ||
                    (Self.isFrontmost && (visibleTaskID == taskID || inspectedTask() == taskID)) {
                    onWithdraw?(id)
                }
            } catch {
                notice = "Openlist couldn’t show an alert. Check \(Self.destinationTitle) for updates."
            }
        }
    }

    private static var isFrontmost: Bool {
        #if os(macOS)
        NSApp?.isActive == true
        #else
        UIApplication.shared.applicationState == .active
        #endif
    }
}

/// Only a visible reply consumes its own update. Observe the reply instead
/// of relying on a fresh appearance when an inspector slides back into view.
struct HandoffAcknowledgement: ViewModifier {
    @Environment(\.scenePhase) private var phase
    let connection: ChatGPTConnection
    let taskID: UUID
    let visible: Bool

    private var replyID: UUID? {
        guard visible, let job = connection.handoffs[taskID], job.needsAttention,
              phase == .active || connection.banner?.id == job.id else { return nil }
        return job.id
    }

    func body(content: Content) -> some View {
        content.onChange(of: replyID, initial: true) { _, id in
            if let id { connection.withdraw(id) }
        }
    }
}

struct HandoffBanner: View {
    let connection: ChatGPTConnection
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var hovering = false

    private func title(_ banner: ChatGPTConnection.Banner) -> String? {
        guard let id = banner.taskID else { return nil }
        return connection.handoffs[id]?.request.title ?? connection.planner.entries[id]?.candidate.title
    }

    var body: some View {
        if let banner = connection.banner, connection.showsHandoffs, !connection.viewingHandoffs {
            HStack(spacing: 6) {
                Button {
                    connection.revealTaskID = banner.taskID
                    connection.banner = nil
                    open()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "paperplane")
                            .font(HandoffStyle.label)
                            .frame(width: 30, height: 30)
                            .background(HandoffStyle.well, in: .circle)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            if let task = title(banner) {
                                Text(verbatim: task).font(HandoffStyle.label).lineLimit(1)
                                Text(banner.text).font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                            } else {
                                Text(ChatGPTConnection.destinationTitle).font(HandoffStyle.label)
                                Text(connection.statusSummary).font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                    }
                    .padding(.vertical, 6)
                    .padding(.leading, 9)
                    .frame(minHeight: HandoffStyle.hit)
                    .contentShape(.rect)
                }
                .handoffPress()
                .accessibilityHint("Opens \(ChatGPTConnection.destinationTitle)")
                .accessibilityIdentifier("handoffs.update")
                Button {
                    connection.banner = nil
                } label: {
                    Image(systemName: "xmark").font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                        .frame(minWidth: HandoffStyle.hit, minHeight: HandoffStyle.hit).contentShape(.rect)
                }
                .handoffPress()
                .accessibilityLabel("Dismiss update")
            }
            .foregroundStyle(HandoffStyle.ink)
            .padding(4)
            .frame(maxWidth: 350)
            .background(HandoffStyle.paper, in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(HandoffStyle.edge) }
            .shadow(color: .black.opacity(0.1), radius: 12, y: 4)
            .padding(14)
            .transition(.opacity)
            .onHover { hovering = $0 }
            .task(id: banner.id) {
                AccessibilityNotification.Announcement([title(banner), banner.text].compactMap { $0 }.joined(separator: ". ")).post()
            }
            .task(id: hovering ? nil : banner.id) {
                guard !hovering, !voiceOver else { return }
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled, !hovering, connection.banner?.id == banner.id else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { connection.banner = nil }
            }
        }
    }
}
