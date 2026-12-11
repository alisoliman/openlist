import Foundation
import UserNotifications

// MacNotify and PhoneNotify: what a task's notifications say, the buttons
// each offers, where a snooze moves a reminder, the deadline's morning
// notice, and how a click or a button reads back.
func runTaskNotificationChecks() async {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
    calendar.locale = Locale(identifier: "en_GB")
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        // December 2026: Friday the 11th is the artboards' day.
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    // The buttons.
    check(TaskNotificationCategory.actions(for: TaskNotificationCategory.reminder, picksDay: true)
          == [.done, .inOneHour, .thisEvening, .tomorrow, .pickDay],
          "the Mac's reminder offers Done, then Later's In 1 hour, This evening, Tomorrow and Pick a day…")
    check(TaskNotificationCategory.actions(for: TaskNotificationCategory.reminder, picksDay: false)
          == [.done, .inOneHour, .thisEvening, .tomorrow], "the iPhone's held reminder offers Done and the three snoozes")
    check(TaskNotificationCategory.actions(for: TaskNotificationCategory.eveningReminder, picksDay: false)
          == [.done, .inOneHour, .tomorrow], "an evening reminder has no This evening to move to")
    check(TaskNotificationAction.allCases.map(\.title) == ["Done", "In 1 hour", "This evening", "Tomorrow", "Pick a day…"],
          "the buttons are worded as the artboards word them")
    check(TaskNotificationCategory.reminder(at: at(11, 10), calendar: calendar) == TaskNotificationCategory.reminder
          && TaskNotificationCategory.reminder(at: at(11, 17, 59), calendar: calendar) == TaskNotificationCategory.reminder
          && TaskNotificationCategory.reminder(at: at(11, 18), calendar: calendar) == TaskNotificationCategory.eveningReminder,
          "from the evening's hour on, a reminder goes in the evening's category")
    let categories = NotificationService.categories
    func category(_ id: String) -> UNNotificationCategory? { categories.first { $0.identifier == id } }
    let reminder = category(TaskNotificationCategory.reminder)
    check(reminder?.actions.map(\.title) == ["Done", "In 1 hour", "This evening", "Tomorrow", "Pick a day…"],
          "the registered reminder category carries the Mac's buttons in order")
    check(reminder?.actions.last?.options.contains(.foreground) == true
          && reminder?.actions.dropLast().allSatisfy { !$0.options.contains(.foreground) } == true,
          "only Pick a day… brings Openlist forward; Done and the snoozes work from the notification")
    check(category(TaskNotificationCategory.eveningReminder)?.actions.map(\.title) == ["Done", "In 1 hour", "Tomorrow", "Pick a day…"],
          "the evening category leaves This evening out")
    check(category(TaskNotificationCategory.deadline)?.actions.isEmpty == true, "a deadline notice offers no buttons, as drawn")
    check(category(NotificationService.calendarStartCategory)?.actions.map(\.title) == ["Start focus", "Done", "In 15 minutes"]
          && category(NotificationService.calendarHeadsUpCategory)?.actions.map(\.title) == ["Done"],
          "planned work's nudges speak the reminders' words: Start focus, Done, In 15 minutes")
    let identifiers = Set(categories.flatMap { $0.actions.map(\.identifier) })
    check(!identifiers.contains("openlist.calendar.done-task") && !identifiers.contains("openlist.calendar.open-plan")
          && categories.count == 5, "the old Complete task and Open plan buttons are gone")

    // Snoozes.
    let friday = at(11, 10, 0, 23)
    check(ReminderSnooze.inOneHour.date(remindedAt: at(11, 10), now: friday, calendar: calendar) == at(11, 11),
          "In 1 hour is an hour from now, to the minute: 11:00")
    check(ReminderSnooze.thisEvening.date(remindedAt: at(11, 10), now: friday, calendar: calendar) == at(11, Tonight.hour),
          "This evening is the app's evening hour today")
    check(ReminderSnooze.thisEvening.date(remindedAt: at(11, 17), now: at(11, 18, 30), calendar: calendar) == at(11, 19, 30),
          "This evening chosen once the evening has begun reminds in an hour")
    check(ReminderSnooze.tomorrow.date(remindedAt: at(11, 10), now: at(11, 10, 2), calendar: calendar) == at(12, 10),
          "Tomorrow is the next day at the clock time the reminder went off at: Sat 10:00")
    check(ReminderSnooze.tomorrow.date(remindedAt: at(10, 21, 15), now: at(11, 0, 30), calendar: calendar) == at(12, 21, 15),
          "a reminder seen after midnight snoozes to the day after today, not to today")

    // The line under the title.
    check(ReminderWording.detail(list: "Home", due: at(11, 10), includesTime: true, isEvening: false, remindsAt: at(11, 10),
                                 calendar: calendar) == "Home · 10:00", "a reminder reads its list and time: Home · 10:00")
    check(ReminderWording.detail(list: "Home", due: at(11, 10), includesTime: true, isEvening: false, remindsAt: at(10, 18),
                                 calendar: calendar) == "Home · Tomorrow · 10:00", "a day before, it says which day")
    check(ReminderWording.detail(list: "Home", due: at(11, 0), includesTime: false, isEvening: true, remindsAt: at(11, 9),
                                 calendar: calendar) == "Home · Tonight", "this evening's task says Tonight")
    check(ReminderWording.detail(list: "Home", due: at(11, 0), includesTime: false, isEvening: false, remindsAt: at(11, 9),
                                 calendar: calendar) == "Home", "a day's own task reminded that day says only its list")
    check(ReminderWording.detail(list: "", due: nil, includesTime: false, isEvening: false, remindsAt: at(11, 9),
                                 calendar: calendar).isEmpty, "a reminder with nothing to add adds nothing")
    let worded = ReminderIntent(id: UUID(), occurrenceID: UUID(), title: "Call the landlord about the boiler", listName: "Home",
                                date: at(11, 10), inactiveReason: nil, detail: "Home · 10:00",
                                category: TaskNotificationCategory.reminder)
    let request = SystemReminderNotificationClient.request(for: worded)
    check(request.content.title == "Call the landlord about the boiler" && request.content.body == "Home · 10:00"
          && request.content.categoryIdentifier == TaskNotificationCategory.reminder,
          "the reminder posts as MacNotify draws it, in the category whose buttons it offers")
    check((request.content.userInfo["remindsAt"] as? Double) == at(11, 10).timeIntervalSinceReferenceDate,
          "the request keeps the moment it reminds at, for Tomorrow's clock time")
    let unworded = ReminderIntent(id: UUID(), occurrenceID: UUID(), title: "Old", listName: "Home", date: at(11, 10), inactiveReason: nil)
    check(unworded.body == "Home", "an intent with no line of its own says its list, never 'Task reminder'")

    // Reading a response back.
    let taskID = UUID(), occurrence = UUID()
    let info: [AnyHashable: Any] = ["blockID": taskID.uuidString, "occurrenceID": occurrence.uuidString,
                                    "remindsAt": at(11, 10).timeIntervalSinceReferenceDate]
    let tomorrow = TaskNotificationResponse(action: TaskNotificationAction.tomorrow.rawValue, userInfo: info, deliveredAt: at(11, 10, 3))
    check(tomorrow == TaskNotificationResponse(kind: .action(.tomorrow), taskID: taskID, occurrenceID: occurrence, remindedAt: at(11, 10)),
          "a button reads back as its action, on the task and occurrence it was about, with when it reminded")
    check(TaskNotificationResponse(action: UNNotificationDefaultActionIdentifier, userInfo: info, deliveredAt: .now)?.kind == .open,
          "a click on it opens the task")
    check(TaskNotificationResponse(action: UNNotificationDismissActionIdentifier, userInfo: info, deliveredAt: .now) == nil
          && TaskNotificationResponse(action: "openlist.calendar.done-task", userInfo: info, deliveredAt: .now) == nil
          && TaskNotificationResponse(action: TaskNotificationAction.done.rawValue, userInfo: [:], deliveredAt: .now) == nil,
          "a dismissal, a retired button or a notification with no task does nothing")
    check(TaskNotificationResponse(action: TaskNotificationAction.inOneHour.rawValue, userInfo: ["blockID": taskID.uuidString],
                                   deliveredAt: at(11, 10, 5))?.remindedAt == at(11, 10, 5),
          "an older reminder without its moment snoozes from when it was delivered")

    // Deadline notices.
    let passport = DeadlineNotice.Subject(id: UUID(), occurrenceID: UUID(), title: "Renew passport", list: "Travel",
                                          deadline: at(13, 0))
    let early = DeadlineNotice.plan([passport], scheduled: [:], now: at(11, 8), limit: nil, calendar: calendar)
    check(early.notices.count == 1 && early.notices[0].date == at(11, MorningNotice.hour)
          && early.notices[0].title == "Due Sunday: Renew passport" && early.notices[0].detail == "Travel · not planned yet",
          "two mornings before Sunday's deadline: Due Sunday: Renew passport · Travel · not planned yet")
    let key = DeadlineNotice.key(for: passport, calendar: calendar)
    check(early.scheduled == [key: at(11, MorningNotice.hour)], "the morning it was set for is kept")
    let late = DeadlineNotice.plan([passport], scheduled: [:], now: at(11, 10), limit: nil, calendar: calendar)
    check(late.notices.first?.date == at(12, MorningNotice.hour) && late.notices.first?.title == "Due tomorrow: Renew passport",
          "a deadline set after that morning gets the next one: Due tomorrow")
    let gone = DeadlineNotice.plan([passport], scheduled: early.scheduled, now: at(11, 10), limit: nil, calendar: calendar)
    check(gone.notices.isEmpty && gone.scheduled == early.scheduled, "once its morning has gone by, a deadline gets no second notice")
    let kept = DeadlineNotice.plan([passport], scheduled: early.scheduled, now: at(11, 8, 30), limit: nil, calendar: calendar)
    check(kept.notices.map(\.date) == [at(11, MorningNotice.hour)], "a notice still to come keeps its morning")
    let past = DeadlineNotice.plan([passport], scheduled: early.scheduled, now: at(14, 8), limit: nil, calendar: calendar)
    check(past.notices.isEmpty && past.scheduled.isEmpty, "a deadline gone by is forgotten")
    let onTheDay = DeadlineNotice.plan([passport], scheduled: [:], now: at(13, 7), limit: nil, calendar: calendar)
    check(onTheDay.notices.first?.title == "Due today: Renew passport", "set that morning, before nine: Due today")
    var planned = passport
    planned.due = at(12, 0)
    check(DeadlineNotice.detail(planned, on: at(11, 9), calendar: calendar) == "Travel · planned for tomorrow",
          "a task planned before its deadline says the day it's planned for")
    planned.due = at(11, 15)
    planned.includesTime = true
    check(DeadlineNotice.detail(planned, on: at(11, 9), calendar: calendar) == "Travel · planned for today · 15:00",
          "planned for today at a time")
    planned.due = at(17, 0)
    planned.includesTime = false
    check(DeadlineNotice.detail(planned, on: at(11, 9), calendar: calendar) == "Travel · planned for Thu 17",
          "planned for a later day, as a row's chip says it")
    var far = passport
    far.deadline = at(31, 0)
    check(DeadlineNotice.title(far, on: at(29, 9), calendar: calendar) == "Due Thursday: Renew passport"
          && DeadlineNotice.title(far, on: at(21, 9), calendar: calendar) == "Due 31 Dec: Renew passport",
          "a deadline within the week is its weekday, further off its date")
    let many = (0..<12).map { index in
        DeadlineNotice.Subject(id: UUID(), occurrenceID: UUID(), title: "Task \(index)", list: "Home", deadline: at(13 + index, 0))
    }
    let capped = DeadlineNotice.plan(many, scheduled: [:], now: at(11, 8), limit: 8, calendar: calendar)
    check(capped.notices.count == 8 && capped.notices.map(\.title).first == "Due Sunday: Task 0"
          && capped.notices == capped.notices.sorted { $0.date < $1.date },
          "under the iPhone's limit only the soonest notices are set")
    check(capped.scheduled.count == 8 && Set(capped.scheduled.keys) == Set(capped.notices.map(\.key)),
          "and only they are recorded, so the ninth is planned again once a place frees up")
    let notice = early.notices[0]
    check(DeadlineNotice.changes(desired: [notice], pending: [notice]) == ([], []), "a notice already held is left as it is")
    let renamed = DeadlineNotice(id: notice.id, occurrenceID: notice.occurrenceID, title: "Due Sunday: Renew both passports",
                                 detail: notice.detail, date: notice.date)
    check(DeadlineNotice.changes(desired: [renamed], pending: [notice]) == ([notice.identifier], [renamed]),
          "a renamed task's notice is replaced")
    check(DeadlineNotice.changes(desired: [], pending: [notice]) == ([notice.identifier], []), "a notice no longer wanted is taken back")
    let deadlineRequest = NotificationService.request(for: notice)
    check(deadlineRequest.identifier == "openlist.deadline.\(passport.id.uuidString)"
          && deadlineRequest.content.categoryIdentifier == TaskNotificationCategory.deadline
          && deadlineRequest.content.title == "Due Sunday: Renew passport" && deadlineRequest.content.body == "Travel · not planned yet"
          && UUID(uuidString: deadlineRequest.identifier) == nil,
          "a deadline notice posts under its own identifier, apart from the task's reminder")
    #if os(macOS)
    check(DeadlineNotice.pendingLimit == nil, "the Mac keeps every deadline notice")
    #endif

    // Keeping them with the OS.
    let suite = "openlist.deadline-notices-check.\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var moment = at(11, 8)
    let client = FakeDeadlineClient()
    client.authorized = false
    let notices = DeadlineNotices(client: client, defaults: defaults, now: { moment }, calendar: { calendar })
    notices.reconcile([passport])
    await notices.waitUntilIdle()
    check(client.adds.isEmpty && notices.scheduled.isEmpty,
          "with notifications off, nothing is set and nothing is recorded as set")
    moment = at(11, 9, 30)
    client.authorized = true
    notices.refresh()
    await notices.waitUntilIdle()
    let morning = calendar.date(bySettingHour: MorningNotice.hour, minute: 0, second: 0,
                                of: calendar.date(byAdding: .day, value: 1, to: at(11, 0))!)!
    check(client.adds.map(\.title) == ["Due tomorrow: Renew passport"] && client.adds.first?.date == morning
          && notices.scheduled == [key: morning],
          "allowed later that morning, the deadline still gets its notice, the next morning's")
    notices.refresh()
    await notices.waitUntilIdle()
    check(client.adds.count == 1, "a notice the OS holds isn't added again")
    var planner = passport
    planner.id = UUID()
    planner.title = "Book the ryokan"
    client.addFailures = 1
    notices.reconcile([passport, planner])
    await notices.waitUntilIdle()
    check(notices.scheduled[DeadlineNotice.key(for: planner, calendar: calendar)] == nil,
          "a notice the OS turned down isn't recorded as set")
    notices.refresh()
    await notices.waitUntilIdle()
    check(client.notices["openlist.deadline.\(planner.id.uuidString)"] != nil
          && notices.scheduled[DeadlineNotice.key(for: planner, calendar: calendar)] != nil, "and is set at the next pass")
    client.deliveredIDs = ["openlist.deadline.\(passport.id.uuidString)"]
    notices.reconcile([planner])
    await notices.waitUntilIdle()
    check(client.notices["openlist.deadline.\(passport.id.uuidString)"] == nil && client.deliveredIDs.isEmpty,
          "a task done or without its deadline takes its notice back, from Notification Center too")
    client.holdNextAdd = true
    var restored = passport
    restored.id = UUID()
    notices.reconcile([restored])
    for _ in 0..<1000 where client.addContinuation == nil { await Task.yield() }
    notices.resetForLibraryRestore()
    // The service takes every request away as the restore begins.
    client.notices.removeAll()
    client.releaseAdd()
    await notices.waitUntilIdle()
    check(notices.scheduled.isEmpty, "a library restore keeps no moment of the old library, even one set as it began")
    check(client.notices.isEmpty, "and an old notice the OS took after the restore began is taken away again")

    // Before the library's first read, nothing is taken for the truth.
    let unread = FakeDeadlineClient()
    let held = DeadlineNotice(id: passport.id, occurrenceID: passport.occurrenceID, title: "Due Sunday: Renew passport",
                              detail: "Travel · not planned yet", date: at(11, 9), key: key)
    unread.notices[held.identifier] = held
    defaults.set([key: at(11, 9).timeIntervalSinceReferenceDate], forKey: DeadlineNotices.scheduleKey)
    let unreadNotices = DeadlineNotices(client: unread, defaults: defaults, now: { moment }, calendar: { calendar })
    unreadNotices.refresh()
    await unreadNotices.waitUntilIdle()
    check(unread.notices[held.identifier] != nil && unreadNotices.scheduled == [key: at(11, 9)],
          "a pass before the library is read, as notifications become allowed, keeps the notices and mornings it has")

    // Waiting for both before a background launch ends.
    let reminderClient = FakeReminderClient()
    let deadlineClient = FakeDeadlineClient()
    let service = NotificationService(reminders: ReminderRecovery(client: reminderClient, now: { moment }),
                                      deadlines: DeadlineNotices(client: deadlineClient, defaults: defaults, now: { moment }, calendar: { calendar }))
    defaults.removeObject(forKey: DeadlineNotices.scheduleKey)
    let snoozed = ReminderIntent(id: UUID(), occurrenceID: UUID(), title: "Call the landlord about the boiler", listName: "Home",
                                 date: at(11, 10, 30), inactiveReason: nil)
    service.reconcileReminders([snoozed])
    service.reconcileDeadlineNotices([passport])
    let settled = await service.waitUntilIdle()
    check(settled && reminderClient.requests[snoozed.id] != nil && deadlineClient.notices.count == 1,
          "once the service is idle, the snoozed reminder and the deadline notice are with the OS")
    // A notification center that stalls: the wait gives up in time.
    reminderClient.holdNextAdd = true
    let stalled = ReminderIntent(id: UUID(), occurrenceID: UUID(), title: "Order new water filters", listName: "Home",
                                 date: at(11, 16, 30), inactiveReason: nil)
    service.reconcileReminders([snoozed, stalled])
    let clock = ContinuousClock(), started = clock.now
    let finished = await service.waitUntilIdle(timeout: .milliseconds(300))
    check(!finished && clock.now - started < .seconds(2), "a stalled request lets the handler go after its few moments")
    reminderClient.releaseAdd()
    let answered = await service.waitUntilIdle()
    check(answered && reminderClient.requests[stalled.id] != nil, "and the service settles once the OS answers")

    // Allowed later: the deadlines follow.
    let laterReminders = FakeReminderClient()
    laterReminders.permission = .notDetermined
    let laterDeadlines = FakeDeadlineClient()
    laterDeadlines.authorized = false
    defaults.removeObject(forKey: DeadlineNotices.scheduleKey)
    let later = NotificationService(reminders: ReminderRecovery(client: laterReminders, now: { moment }),
                                    deadlines: DeadlineNotices(client: laterDeadlines, defaults: defaults, now: { moment }, calendar: { calendar }))
    later.reconcileDeadlineNotices([passport])
    await later.waitUntilIdle()
    check(laterDeadlines.adds.isEmpty, "no deadline notice before notifications are allowed")
    laterDeadlines.authorized = true
    _ = await later.reminders.requestPermission()
    await later.waitUntilIdle()
    check(laterDeadlines.adds.count == 1, "allowing notifications sets the deadline notices waiting for it")
}
