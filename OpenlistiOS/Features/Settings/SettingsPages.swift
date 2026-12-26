//
//  SettingsPages.swift
//  OpenlistiOS
//

import CoreSpotlight
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

/// One of Settings' pages, in Settings' style: back, the title, cards.
struct SettingsPageScreen: View {
    let page: SettingsPage

    var body: some View {
        OLScreen(identifier: PhoneRoute.settingsPage(page).screenIdentifier) {
            SettingsPageHeader(title: page.title, route: .settingsPage(page))
        } content: {
            switch page {
            case .appearance: AppearancePage()
            case .swipes: TaskSwipeSettingsSection()
            case .notifications: NotificationsPage()
            case .badge: BadgePage()
            case .labels: LabelsPage()
            case .sync: SyncPage()
            case .backups: BackupsPage()
            }
        }
    }
}

extension SettingsPage {
    var title: String {
        switch self {
        case .appearance: "Appearance"
        case .swipes: "Swipe actions"
        case .notifications: "Notifications"
        case .badge: "App icon badge"
        case .labels: "Labels"
        case .sync: "iCloud"
        case .backups: "Backups"
        }
    }
}

/// A Settings page's top: the round way back and its title.
struct SettingsPageHeader: View {
    let title: String
    let route: PhoneRoute
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OLPageBar {
                OLRoundBackButton(env.backTitle(for: route)) { env.navigator.pop() }
            } trailing: {}
            OLTitle(title)
                .padding(.horizontal, OLMetrics.contentInset)
                .padding(.top, 8)
        }
    }
}

/// A note under a card, in the secondary grey.
private struct SettingsNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(OLFont.meta)
            .foregroundStyle(OL.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.top, 8)
    }
}

/// A choice in a Settings card: its name and a ✓ when picked.
private struct SettingsChoice: View {
    let title: String
    let isOn: Bool
    var first = false
    var identifier: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.callout)
                    .foregroundStyle(OL.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(OL.ink)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 48)
            .contentShape(.rect)
            .contentShape(.hoverEffect, OLTaskRowMetrics.cardHighlightShape)
            .overlay(alignment: .top) { if !first { Rectangle().fill(OL.line).frame(height: 1) } }
        }
        .buttonStyle(OLRowPressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(identifier ?? "", isEnabled: identifier != nil)
    }
}

// MARK: - Appearance

private struct AppearancePage: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style

    var body: some View {
        @Bindable var settings = env.settings
        SettingsCard {
            ForEach(Array(AppSettings.Appearance.allCases.enumerated()), id: \.element) { index, appearance in
                SettingsChoice(title: appearance == .system ? "Auto" : appearance.title, isOn: settings.appearance == appearance,
                               first: index == 0, identifier: "settings.appearance.\(appearance.rawValue)") {
                    withAnimation(style.fading(OLStyle.snappy)) { settings.appearance = appearance }
                }
                .accessibilityHint(appearance == .system ? "Follows the system appearance." : "")
            }
        }
        .olHaptic(.selection, trigger: settings.appearance)
        .padding(.top, 14)
    }
}

// MARK: - Notifications

private struct NotificationsPage: View {
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let recovery = NotificationService.shared.reminders
        let pending = recovery.statuses.values.filter { $0 == .accepted }.count
        let queued = recovery.statuses.values.filter { $0 == .queued }.count
        let failed = recovery.statuses.values.filter {
            if case .failed = $0 { return true }
            return false
        }.count
        VStack(alignment: .leading, spacing: 0) {
            SettingsCard {
                SettingsLine("Alerts", symbol: "bell", value: permissionTitle, identifier: "settings.notificationsPermission") {
                    switch recovery.authorization {
                    case .notDetermined:
                        Task { _ = await NotificationService.shared.requestAuthorization() }
                    case .denied, .authorized, .unavailable:
                        Self.openNotificationSettings()
                    case .unknown: break
                    }
                }
                .disabled(recovery.isSimulated || recovery.isRequestingAuthorization || recovery.authorization == .unknown)
                SettingsLine("Reminders", symbol: "clock",
                             value: recovery.isRefreshing ? "Checking…" : "\(pending) pending", first: false,
                             identifier: "settings.retryReminders") {
                    env.store.refreshAllReminders()
                    recovery.refresh(retryFailures: true)
                }
                .disabled(recovery.isRefreshing)
                .accessibilityHint("Checks and retries future reminders")
            }
            if recovery.authorization == .denied || recovery.authorization == .unavailable, !recovery.isSimulated {
                SettingsNote("Turn on notifications in Settings to get reminders.")
            }
            if recovery.isSimulated || queued > 0 || failed > 0 || recovery.recoveryError != nil
                || recovery.libraryReadError != nil || recovery.authorizationError != nil {
                SettingsNote(recovery.authorizationError ?? recovery.libraryReadError ?? recovery.recoveryError
                    ?? (recovery.isSimulated ? "No alerts in this preview."
                        : [failed > 0 ? "\(failed) couldn’t be scheduled." : nil,
                           queued > 0 ? "\(queued) waiting for earlier reminders." : nil].compactMap { $0 }.joined(separator: " ")))
            }
        }
        .padding(.top, 14)
        .task {
            env.store.refreshAllReminders()
            recovery.refresh()
        }
    }

    private var permissionTitle: String {
        let recovery = NotificationService.shared.reminders
        if recovery.isSimulated { return "Simulated" }
        return switch recovery.authorization {
        case .unknown: "Checking…"
        case .notDetermined: "Allow"
        case .denied, .unavailable: "Off"
        case .authorized: "On"
        }
    }

    static func openNotificationSettings() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

// MARK: - Badge

/// The app icon's badge: none, what waits in the Inbox, or what's left for
/// today. Kept on this iPhone.
enum PhoneBadge {
    enum Kind: String, CaseIterable {
        case none, inbox, today

        var title: String {
            switch self {
            case .none: "None"
            case .inbox: "Inbox"
            case .today: "Today"
            }
        }
    }

    static let settingKey = "settings.appIconBadge"
    static let defaultKind = Kind.none

    /// The number the badge shows for `kind`.
    @MainActor
    static func count(_ kind: Kind, env: PhoneEnvironment, library: NextLibrary) -> Int {
        switch kind {
        case .none:
            return 0
        case .inbox:
            return library.inboxQueue(triage: env.triage, closing: env.actions.closing, now: env.now).count
        case .today:
            let progress = TodayAgenda(tasks: library.tasks, closing: env.actions.closing, now: env.now,
                                       calendar: env.settings.calendar).progress
            return progress.total - progress.done
        }
    }

    /// Sets the icon's badge; nothing shows unless notifications may badge it.
    static func set(_ count: Int) {
        PhoneBadgeWriter.shared.set(count)
    }
}

/// Writes the icon's badge one count at a time, each waited for, so an
/// older count never lands after a newer one; only the newest waiting is
/// written, and a count already on the badge isn't written again.
@MainActor
final class PhoneBadgeWriter {
    static let shared = PhoneBadgeWriter { count in
        guard ReviewSession.identifier == nil else { return true }
        // The async call: a completion handler made here would be the main
        // actor's, called on the notification center's own queue.
        return (try? await UNUserNotificationCenter.current().setBadgeCount(count)) != nil
    }

    /// Writes a count; false when it didn't take (not yet allowed), so the
    /// same count is tried again next time.
    private let write: @MainActor (Int) async -> Bool
    private var wanted: Int?
    private var written: Int?
    private var writing: Task<Void, Never>?

    init(write: @escaping @MainActor (Int) async -> Bool) {
        self.write = write
    }

    func set(_ count: Int) {
        wanted = max(0, count)
        guard writing == nil else { return }
        writing = Task {
            while let next = wanted, next != written {
                guard await write(next) else { written = nil; break }
                written = next
            }
            writing = nil
        }
    }

    /// Returns once what's waiting is written (tests).
    func settled() async {
        while let writing { await writing.value }
    }
}

/// Keeps the app icon's badge in step with the library and the setting,
/// and with the day: at midnight (Today's count starts over) and as the
/// app goes to the background, when the count is read again at that moment.
struct PhoneBadgeKeeper: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @AppStorage(PhoneBadge.settingKey, store: ReviewSession.defaults) private var kind = PhoneBadge.defaultKind
    /// Bumped at a new day or a change of clock, which the library doesn't see.
    @State private var dayChanges = 0

    var body: some View {
        let count = PhoneBadge.count(kind, env: env, library: library)
        Color.clear
            .accessibilityHidden(true)
            .onChange(of: count, initial: true) { _, count in PhoneBadge.set(count) }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in dayChanges += 1 }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                dayChanges += 1
            }
            .onChange(of: dayChanges) { PhoneBadge.set(PhoneBadge.count(kind, env: env, library: library)) }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                PhoneBadge.set(PhoneBadge.count(kind, env: env, library: library))
            }
    }
}

private struct BadgePage: View {
    @AppStorage(PhoneBadge.settingKey, store: ReviewSession.defaults) private var kind = PhoneBadge.defaultKind
    @Environment(\.olStyle) private var style

    var body: some View {
        let permission = NotificationService.shared.reminders.authorization
        VStack(alignment: .leading, spacing: 0) {
            SettingsCard {
                ForEach(Array(PhoneBadge.Kind.allCases.enumerated()), id: \.element) { index, option in
                    SettingsChoice(title: option == .today ? "Remaining today" : option.title,
                                   isOn: kind == option, first: index == 0, identifier: "settings.badge.\(option.rawValue)") {
                        withAnimation(style.fading(OLStyle.snappy)) { kind = option }
                    }
                }
            }
            .olHaptic(.selection, trigger: kind)
            if kind != .none, permission == .notDetermined || permission == .denied || permission == .unavailable {
                SettingsNote("Allow notifications to show badges.")
            } else if kind == .today {
                SettingsNote("For a progress ring, add the Today widget.")
            }
        }
        .padding(.top, 14)
    }
}

// MARK: - Labels

/// Every label with how many open tasks wear it; a tap shows them (Find on
/// it, in the main workspace, Settings going), as the iPhone has no other
/// way to browse a label now Lists has no ⋯; holding one renames or deletes
/// it (Undo brings it back on its tasks), and a label can be added.
private struct LabelsPage: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @State private var renaming: TaskLabel?
    @State private var name = ""
    @State private var newName = ""
    @FocusState private var adding: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsCard {
                ForEach(Array(library.labels.enumerated()), id: \.element.id) { index, label in
                    row(label, first: index == 0)
                        .transition(.opacity)
                }
                HStack(spacing: 12) {
                    SettingsGlyph(symbol: "plus")
                    TextField("New label", text: $newName, prompt: Text("New label").foregroundStyle(OL.muted))
                        .font(.callout)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($adding)
                        .submitLabel(.done)
                        .onSubmit(add)
                        .accessibilityIdentifier("settings.labels.new")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 48)
                .overlay(alignment: .top) { if !library.labels.isEmpty { Rectangle().fill(OL.line).frame(height: 1) } }
            }
            .animation(style.fading(OLStyle.snappy), value: library.labels.map(\.id))
            if !library.labels.isEmpty {
                SettingsNote("Hold a label to rename or delete it.")
            }
        }
        .padding(.top, 14)
        .alert("Rename label", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $name)
                .textInputAutocapitalization(.never)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                if let label = renaming { rename(label) }
            }
        }
    }

    private func row(_ label: TaskLabel, first: Bool) -> some View {
        // The open tasks Find shows for it, not those in archived lists.
        let count = library.openCount(label: label.id)
        let key = library.findQuery.key(for: label)
        return Button {
            // In the main workspace, not inside Settings: the sheet goes
            // and Find opens where the lift, the date sheet and the rest
            // of a page's layers can reach its rows.
            env.navigator.show(.find(key))
        } label: {
            HStack(spacing: 12) {
                SettingsGlyph(symbol: "tag")
                Text(label.name)
                    .font(.callout)
                    .foregroundStyle(OL.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(OL.muted)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(OL.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 48)
            .contentShape(.rect)
            .contentShape(.hoverEffect, OLTaskRowMetrics.cardHighlightShape)
            .overlay(alignment: .top) { if !first { Rectangle().fill(OL.line).frame(height: 1) } }
        }
        .buttonStyle(OLRowPressStyle())
        .contextMenu {
            Button("Rename", systemImage: "pencil") {
                name = label.name
                renaming = label
            }
            Button("Delete", systemImage: "trash", role: .destructive) { delete(label) }
        }
        .accessibilityLabel(label.name)
        .accessibilityValue(count == 1 ? "1 open task" : "\(count) open tasks")
        .accessibilityHint("Shows its tasks")
        .accessibilityAction(named: "Rename") {
            name = label.name
            renaming = label
        }
        .accessibilityAction(named: "Delete") { delete(label) }
        .accessibilityIdentifier("settings.label.\(label.name)")
    }

    private func rename(_ label: TaskLabel) {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard !typed.isEmpty, typed != label.name else { return }
        do {
            try env.store.renameLabel(label, to: typed)
            env.haptics.play(.success)
        } catch {
            env.tray.show("There’s already a label called \(typed).", icon: "exclamationmark.circle", tone: .neutral, seconds: 4)
            env.haptics.play(.error)
        }
    }

    private func delete(_ label: TaskLabel) {
        let store = env.store
        guard let deleted = withAnimation(style.fading(OLStyle.snappy), { store.deleteLabel(label) }) else { return }
        env.haptics.play(.warning)
        env.tray.show("Deleted #\(label.name)", icon: "tag", tone: .neutral, seconds: 6) {
            _ = store.restoreDeletedLabel(deleted)
        }
    }

    private func add() {
        let typed = newName.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard !typed.isEmpty else { return }
        withAnimation(style.fading(OLStyle.snappy)) { _ = env.store.findOrCreateLabel(named: typed) }
        env.store.save()
        newName = ""
        adding = true
    }
}

// MARK: - iCloud

private struct SyncPage: View {
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let state = env.sync.state
        let words = SyncWords(state, now: env.now)
        VStack(alignment: .leading, spacing: 0) {
            SettingsCard {
                HStack(spacing: 12) {
                    SettingsGlyph(symbol: "cloud")
                    Text("Sync")
                        .font(.callout)
                        .foregroundStyle(OL.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(words.short)
                        .font(.subheadline)
                        .foregroundStyle(words.tint ?? OL.muted)
                        .accessibilityIdentifier("settings.sync.state")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 48)
                .accessibilityElement(children: .combine)
                switch state.account {
                case .failed, .temporarilyUnavailable:
                    SettingsLine("Check again", symbol: "arrow.clockwise", first: false) { env.sync.checkAccount() }
                default:
                    EmptyView()
                }
            }
            SettingsNote(words.detail)
        }
        .padding(.top, 14)
    }
}

// MARK: - Backups

private struct BackupsPage: View {
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let synced = env.sync.state.isEnabled
        VStack(alignment: .leading, spacing: 0) {
            SettingsCard {
                HStack(spacing: 12) {
                    SettingsGlyph(symbol: "icloud")
                    Text("iCloud sync")
                        .font(.callout)
                        .foregroundStyle(OL.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(synced ? "On" : "Off")
                        .font(.subheadline)
                        .foregroundStyle(OL.muted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 48)
                .accessibilityElement(children: .combine)
            }
            SettingsNote(synced
                ? "Openlist on Mac can keep up to 14 daily backups."
                : "Saved on this device only. Export as Markdown to keep a copy.")
        }
        .padding(.top, 14)
    }
}

// MARK: - Spotlight and Siri

/// Settings › Spotlight and Siri on the iPhone: the open tasks, indexed on
/// this device only by the Mac's `SpotlightIndex` (`PhoneEnvironment.spotlight`),
/// so Spotlight finds them and Siri can suggest them. Tapping a result opens
/// the task.
enum PhoneSpotlight {
    /// The task a Spotlight result names, from the activity it opened with.
    static func taskID(in activity: NSUserActivity) -> UUID? {
        (activity.userInfo?[CSSearchableItemActivityIdentifier] as? String).flatMap(UUID.init(uuidString:))
    }
}
