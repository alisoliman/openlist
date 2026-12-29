//
//  NextSettingsNotifications.swift
//  openlist
//
//  Settings' Notifications group: permission, reminder scheduling and its
//  recovery, and planned-work nudges.
//

import SwiftUI

struct NXNotificationSettings: View {
    @Environment(AppEnvironment.self) private var env
    let title: String
    private var recovery: ReminderRecovery { NotificationService.shared.reminders }

    var body: some View {
        @Bindable var calendar = env.calendar
        let accepted = recovery.statuses.values.filter { $0 == .accepted }.count
        let expired = recovery.statuses.values.filter { $0 == .expired }.count
        NXSettingsGroup(title: title) {
            NXSettingRow(label: "Permission") {
                NXSettingStatus(text: recovery.isSimulated ? "Simulated" : recovery.authorization.title)
                if recovery.authorization == .denied {
                    Button("Open Settings…", action: openNotificationSettings)
                } else if recovery.authorization == .notDetermined {
                    Button("Allow Notifications") { Task { _ = await recovery.requestPermission() } }
                        .disabled(recovery.isRequestingAuthorization)
                }
            }
            .help("Focus and system settings can silence alerts.")
            if let error = recovery.libraryReadError ?? recovery.authorizationError ?? recovery.recoveryError {
                NXSettingRow(label: "Reminders need attention", hint: error, hintColor: NX.amberText, selectable: true)
            }
            NXSettingRow(label: "Reminders", hint: recovery.isSimulated ? "No alerts in this preview." : "") {
                NXSettingStatus(text: "\(accepted) pending · \(expired) expired")
                Button(recovery.isRefreshing ? "Checking…" : "Retry") {
                    env.store.refreshAllReminders()
                    recovery.refresh(retryFailures: true)
                }
                .disabled(recovery.isRefreshing)
                .accessibilityLabel(recovery.isRefreshing ? "Checking reminders" : "Retry future reminders")
                .help("Retries future reminders only. Saved times are kept if scheduling fails.")
            }
            ForEach(recovery.intents.values.filter { recovery.statuses[$0.id]?.needsRecovery == true }
                .sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }) { intent in
                let status = recovery.statuses[intent.id]
                let failure: String? = if case .failed(let message) = status { message } else { nil }
                let hint = ["\(intent.listName) · \(NXFormat.moment(intent.date))",
                            status.map(recovery.title(for:)), failure].compactMap { $0 }.joined(separator: "\n")
                NXSettingRow(label: intent.title, hint: hint, selectable: true) {
                    if let status { ReminderRecoveryActions(taskID: intent.id, status: status) }
                }
            }
            NXSettingToggle(label: "Notify me about planned work", isOn: $calendar.workNotificationsEnabled)
                .help("Alerts appear in the background. Starting a session is always up to you.")
            if env.settings.handsOffTasks {
                NXProjectAlerts()
            }
        }
        .task { env.store.refreshAllReminders(); recovery.refresh() }
    }
}

/// One preference, accessible from both Agents and Notifications.
struct NXProjectAlerts: View {
    @Environment(AppEnvironment.self) private var env
    @State private var requesting = false
    @State private var denied = false

    var body: some View {
        NXSettingToggle(label: "Notify me about coding agents",
                        hint: "When an agent needs you or finishes while you’re away. Task details stay private.",
                        isOn: Binding(get: { env.settings.notifiesHandoffs }, set: change))
            .disabled(requesting)
        if denied {
            NXSettingRow(label: "Allow Openlist notifications in System Settings") {
                Button("Open Settings…", action: openNotificationSettings)
            }
        }
    }

    private func change(_ enabled: Bool) {
        denied = false
        guard enabled else {
            env.settings.notifiesHandoffs = false
            env.handoffs.clearNews()
            return
        }
        requesting = true
        Task {
            let allowed = await NotificationService.shared.allowHandoffAlerts()
            requesting = false
            guard env.handoffs.isOn else { return }
            denied = !allowed
            env.settings.notifiesHandoffs = allowed
        }
    }
}
