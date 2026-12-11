//
//  NotificationService.swift
//  openlist
//

import Foundation
import UserNotifications

/// Schedules local reminders for tasks that carry a time, and the morning
/// notices of deadlines coming up.
///
/// Requests are keyed by the task's id so rescheduling is idempotent: a task
/// that moves date simply replaces its own pending request.
@MainActor
final class NotificationService {
    static let shared = NotificationService()

    static let calendarRequestPrefix = "openlist.calendar.nudge."
    static let calendarStartCategory = "openlist.calendar.start"
    /// Registered by older builds only; kept so installing drops it.
    static let calendarOverrunCategory = "openlist.calendar.overrun"
    static let calendarHeadsUpCategory = "openlist.calendar.heads-up"
    /// Planned work's Start focus; its Done is a reminder's (`TaskNotificationAction.done`).
    static let calendarStartAction = "openlist.calendar.start-task"
    static let calendarLaterAction = "openlist.calendar.later"

    /// iOS keeps only an app's 64 soonest pending local notifications and
    /// drops the rest without a word: deadline notices keep their few
    /// (`DeadlineNotice.pendingLimit`) and reminders the rest. Calendar
    /// nudges are delivered at once, so they never hold one of those places.
    #if os(iOS)
    static let pendingReminderLimit: Int? = 64 - (DeadlineNotice.pendingLimit ?? 0)
    #else
    static let pendingReminderLimit: Int? = nil
    #endif

    private lazy var center = UNUserNotificationCenter.current()
    lazy var reminders: ReminderRecovery = {
        let recovery = Self.makeReminders(center: { self.center })
        watchAuthorization(of: recovery)
        return recovery
    }()
    /// Deadlines' morning notices, set only while notifications are allowed.
    lazy var deadlines = DeadlineNotices(
        client: ReviewSession.identifier == nil && Bundle.main.bundleIdentifier != nil
            ? SystemDeadlineNoticeClient(center: center) : nil,
        defaults: ReviewSession.defaults)
    private var hasRequestedAuthorization = false
    private var categoryInstallation: Task<Void, Never>?

    private init() {}

    /// A service over these, for checks and tests that stand in for the OS.
    init(reminders: ReminderRecovery, deadlines: DeadlineNotices) {
        self.reminders = reminders
        self.deadlines = deadlines
        watchAuthorization(of: reminders)
    }

    /// Notifications allowed, at the prompt or in System Settings: the
    /// deadlines' notices go out too.
    private func watchAuthorization(of reminders: ReminderRecovery) {
        reminders.onAuthorized = { [weak self] in self?.deadlines.refresh() }
    }

    private static func makeReminders(center: () -> UNUserNotificationCenter) -> ReminderRecovery {
        let limit = Self.pendingReminderLimit
        if ReviewSession.identifier != nil {
            if Bundle.main.object(forInfoDictionaryKey: "OpenlistReviewReminderSimulation") as? Bool == true {
                return ReminderRecovery(client: ReviewReminderClient(defaults: ReviewSession.defaults), isSimulated: true,
                                        pendingLimit: limit)
            }
            return ReminderRecovery(client: SystemReminderNotificationClient(center: nil, isEnabled: false), pendingLimit: limit)
        }
        return ReminderRecovery(client: SystemReminderNotificationClient(center: center(), isEnabled: true), pendingLimit: limit)
    }

    /// Returns once the reminders and deadline notices asked for so far have
    /// reached the OS, true, before a notification's button run in the
    /// background lets iOS suspend the app; or after `timeout`, false, so a
    /// notification center that stalls can't hold the app past its time.
    @discardableResult
    func waitUntilIdle(timeout: Duration = .seconds(4)) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while reminders.isRefreshing || deadlines.isBusy {
            if clock.now >= deadline || Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    /// Attaches the delegate that lets reminders show while the app is in
    /// front, makes a click on one open the task and runs its buttons, and
    /// registers the buttons each kind of notification offers. Registering
    /// posts nothing, so review sessions do it too, for the notifications a
    /// simulator push delivers; a process with no bundle (a check suite) has
    /// no notification center to register with.
    @MainActor
    func install(delegate: UNUserNotificationCenterDelegate) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        center.delegate = delegate
        categoryInstallation = Task {
            let existing = await center.notificationCategories()
            let ours = Self.categories
            let unrelated = existing.filter { category in
                !Self.isCalendarCategory(category.identifier) && !ours.contains { $0.identifier == category.identifier }
            }
            center.setNotificationCategories(Set(unrelated).union(ours))
        }
    }

    /// A reminder's Done and snoozes (the Mac's with Pick a day…, which
    /// opens the app), a deadline notice with none, and on the Mac planned
    /// work's Start focus, Done and In 15 minutes, worded as a reminder's.
    static var categories: Set<UNNotificationCategory> {
        func action(_ action: TaskNotificationAction) -> UNNotificationAction {
            #if os(iOS)
            // PhoneNotify draws a tick beside Done.
            let icon = action == .done ? UNNotificationActionIcon(systemImageName: "checkmark") : nil
            return UNNotificationAction(identifier: action.rawValue, title: action.title, options: [], icon: icon)
            #else
            return UNNotificationAction(identifier: action.rawValue, title: action.title,
                                        options: action == .pickDay ? [.foreground] : [])
            #endif
        }
        #if os(iOS)
        let picksDay = false
        #else
        let picksDay = true
        #endif
        var categories: Set<UNNotificationCategory> = [
            UNNotificationCategory(identifier: TaskNotificationCategory.deadline, actions: [], intentIdentifiers: [], options: [])
        ]
        for identifier in [TaskNotificationCategory.reminder, TaskNotificationCategory.eveningReminder] {
            let actions = TaskNotificationCategory.actions(for: identifier, picksDay: picksDay).map(action)
            categories.insert(UNNotificationCategory(identifier: identifier, actions: actions, intentIdentifiers: [], options: []))
        }
        #if os(macOS)
        let start = UNNotificationAction(identifier: calendarStartAction, title: "Start focus", options: [.foreground])
        let later = UNNotificationAction(identifier: calendarLaterAction, title: "In 15 minutes", options: [])
        categories.insert(UNNotificationCategory(identifier: calendarStartCategory, actions: [start, action(.done), later],
                                                 intentIdentifiers: [], options: []))
        categories.insert(UNNotificationCategory(identifier: calendarHeadsUpCategory, actions: [action(.done)],
                                                 intentIdentifiers: [], options: []))
        #endif
        return categories
    }

    // MARK: - Authorization

    func authorizationStatus() async -> UNAuthorizationStatus {
        guard ReviewSession.identifier == nil else { return .notDetermined }
        return await center.notificationSettings().authorizationStatus
    }

    /// Explicit prompt, used by the Settings screen.
    @discardableResult
    func requestAuthorization() async -> Bool {
        guard ReviewSession.identifier == nil else { return false }
        hasRequestedAuthorization = true
        return await reminders.requestPermission()
    }

    // MARK: - Scheduling

    func reconcileReminders(_ intents: [ReminderIntent]) { reminders.reconcile(intents) }

    func reminderReadFailed(_ message: String) { reminders.recordReadFailure(message) }

    /// Fresh-process selection boundary, before any publisher is constructed.
    /// OS removals have no completion callback; the saved-state reconciliation
    /// after bootstrap verifies inventory. Review sessions never touch the OS.
    func beginLibraryRestoreAtStartup() {
        reminders.resetForLibraryRestore()
        deadlines.resetForLibraryRestore()
        if ReviewSession.identifier == nil {
            center.removeAllPendingNotificationRequests()
            center.removeAllDeliveredNotifications()
        }
    }

    /// In-process callers must additionally drain any old serialized add before
    /// publishing a replacement library. Startup has no previous-process tasks.
    func resetForLibraryRestore() async {
        beginLibraryRestoreAtStartup()
        await reminders.waitUntilIdle()
        await deadlines.waitUntilIdle()
    }

    // MARK: - Quiet calendar nudges

    static func isCalendarCategory(_ identifier: String) -> Bool {
        identifier == calendarStartCategory || identifier == calendarOverrunCategory || identifier == calendarHeadsUpCategory
    }

    /// Reuses the reminder authorization flow, but never retries a denied OS
    /// permission. Called only when a background nudge actually needs delivery.
    func authorizeCalendarNudgeIfNeeded() async -> Bool {
        guard ReviewSession.identifier == nil else { return false }
        switch await authorizationStatus() {
        case .authorized, .provisional: return true
        case .notDetermined:
            // A reminder may already have opened the system prompt. Wait for
            // that answer so the current nudge is not discarded mid-prompt.
            if reminders.isRequestingAuthorization { return await reminders.requestPermission() }
            guard !hasRequestedAuthorization else { return false }
            return await requestAuthorization()
        default: return false
        }
    }

    /// Removes only calendar nudges. The retained identifier is returned as
    /// present so relaunches do not alert again for an already delivered nudge.
    @discardableResult
    func clearCalendarNudges(except retainedID: String? = nil) async -> Bool {
        guard ReviewSession.identifier == nil else { return false }
        let requests = await center.pendingNotificationRequests()
        let notifications = await center.deliveredNotifications()
        guard !Task.isCancelled else { return false }
        let identifiers = Set(requests.map(\.identifier) + notifications.map { $0.request.identifier })
            .filter { $0.hasPrefix(Self.calendarRequestPrefix) }
        let stale = identifiers.filter { $0 != retainedID }
        center.removePendingNotificationRequests(withIdentifiers: Array(stale))
        center.removeDeliveredNotifications(withIdentifiers: Array(stale))
        return retainedID.map { identifiers.contains($0) } ?? false
    }

    func removeCalendarNudge(identifier: String) {
        guard ReviewSession.identifier == nil, identifier.hasPrefix(Self.calendarRequestPrefix) else { return }
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    func postCalendarNudge(identifier: String, title: String, body: String,
                           category: String, taskID: UUID, occurrenceID: UUID) async -> Bool {
        guard ReviewSession.identifier == nil, !Task.isCancelled else { return false }
        await categoryInstallation?.value
        guard !Task.isCancelled else { return false }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.categoryIdentifier = category
        content.threadIdentifier = "openlist.calendar"
        content.sound = nil
        content.userInfo = ["blockID": taskID.uuidString, "occurrenceID": occurrenceID.uuidString]
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        do {
            try await center.add(request)
            return true
        } catch { return false }
    }


    // MARK: - Deadline notices

    /// Sets the morning notices of the deadlines coming up (`DeadlineNotices`),
    /// as reminders go out: only while notifications are allowed, never
    /// asking for them, and never in a review session.
    func reconcileDeadlineNotices(_ subjects: [DeadlineNotice.Subject]) {
        deadlines.reconcile(subjects)
    }

    static func request(for notice: DeadlineNotice) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.detail
        content.sound = .default
        content.categoryIdentifier = TaskNotificationCategory.deadline
        content.userInfo = ["blockID": notice.id.uuidString, "occurrenceID": notice.occurrenceID.uuidString,
                            "deadlineKey": notice.key]
        // A moment, as a reminder's: in UTC, so travel doesn't move it.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: notice.date)
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        return UNNotificationRequest(identifier: notice.identifier, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
    }

    /// A pending deadline notice as `request(for:)` made it.
    static func deadlineNotice(from request: UNNotificationRequest) -> DeadlineNotice? {
        guard request.identifier.hasPrefix(DeadlineNotice.prefix),
              let id = UUID(uuidString: String(request.identifier.dropFirst(DeadlineNotice.prefix.count))),
              let occurrence = (request.content.userInfo["occurrenceID"] as? String).flatMap(UUID.init(uuidString:)),
              let date = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() else { return nil }
        return DeadlineNotice(id: id, occurrenceID: occurrence, title: request.content.title, detail: request.content.body, date: date,
                              key: request.content.userInfo["deadlineKey"] as? String ?? "")
    }

    #if DEBUG
    /// Review sessions: posts `OpenlistReviewNotify`'s notification
    /// (`Store.reviewNotification`) from a launch variable or the app's
    /// Info.plist, asking for permission first. The only notification a
    /// review session ever posts.
    func postReviewNotification(from store: Store) {
        guard ReviewSession.identifier != nil, Bundle.main.bundleIdentifier != nil,
              let spec = ProcessInfo.processInfo.environment["OpenlistReviewNotify"]
                ?? Bundle.main.object(forInfoDictionaryKey: "OpenlistReviewNotify") as? String,
              let request = store.reviewNotification(spec) else { return }
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            await categoryInstallation?.value
            try? await center.add(request)
        }
    }
    #endif
}

/// The OS's side of deadline notices.
@MainActor
struct SystemDeadlineNoticeClient: DeadlineNoticeClient {
    let center: UNUserNotificationCenter

    func isAuthorized() async -> Bool {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    func pending() async -> [DeadlineNotice] {
        await center.pendingNotificationRequests().compactMap(NotificationService.deadlineNotice(from:))
    }

    func delivered() async -> [String] {
        await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(DeadlineNotice.prefix) }
    }

    func add(_ notice: DeadlineNotice) async throws {
        try await center.add(NotificationService.request(for: notice))
    }

    func removePending(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func removeDelivered(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}
