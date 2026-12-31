//
//  PhoneEnvironment.swift
//  OpenlistiOS
//

import Foundation
import Observation
import SwiftData
import SwiftUI
import UserNotifications

/// The iPhone's composition root: the Store and everything that keeps it,
/// the widgets, reminders and sync in step, created once at launch.
///
/// It repeats the Mac's startup and sync steps (`AppEnvironment`), because
/// sync correctness comes from running the same Store code the same way:
/// bootstrap from the delegate and the first scene, reconcile after every
/// CloudKit import, and save before the app is suspended. What the Mac does
/// with windows, menus and its Workbench, the phone does with
/// `PhoneNavigator` and `PhoneActions`.
@Observable
@MainActor
final class PhoneEnvironment {
    let store: Store
    let settings: AppSettings
    let chatGPT: ChatGPTConnection
    let taskSwipes: TaskSwipePreferences
    let sync: ICloudSyncMonitor
    /// Edits another device's wrote over, and those not yet gone up to iCloud.
    let syncConflicts: SyncConflictLog
    let calendar: CalendarCoordinator
    let navigator: PhoneNavigator
    let actions: PhoneActions
    /// A page's selection (`PhoneSelect`), one page at a time.
    let selection = PhoneSelection()
    /// The + held and dragged onto the page (`PhoneMagicPlus`).
    let plusDrag = PhonePlusDrag()
    let links: PhoneLinkRouter
    let clock: AppClock
    /// The Inbox's triage pass: what it set aside and how far it's got.
    let triage = TriageSession()
    /// The pass through the lists' tasks with no date, kept the same way.
    let undatedTriage = TriageSession()
    /// This device's library identity, which item links carry.
    let libraryID: UUID?

    var tray: TrayCenter { actions.tray }
    var haptics: PhoneHaptics { actions.haptics }
    /// The environment's time: pass it to the Store's `now:` parameters.
    var now: Date { clock.now }

    private(set) var hasBootstrapped = false
    /// Whether the window has shown, its saved place put back: links wait
    /// for it, so one that launched the app lands on top of that place.
    private(set) var hasShownWindow = false
    /// First launch (`PhoneWelcome`) is up, over Today.
    private(set) var showsWelcome = false
    /// How many remote changes have been merged in, for diagnostics and tests.
    private(set) var remoteChangeCount = 0

    @ObservationIgnored private let platform: PhonePlatform
    @ObservationIgnored private let widgetPublisher: WidgetSnapshotPublisher
    @ObservationIgnored private let widgetCommands: WidgetCommandProcessor
    /// Retained so the notification centre keeps a live delegate.
    @ObservationIgnored private let notificationDelegate = NotificationDelegate()
    @ObservationIgnored private let presence: WorkPresenceHook
    @ObservationIgnored private let seedsReviewFixture: Bool
    @ObservationIgnored private let restoresPlacesOverride: Bool?
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    /// The work Live Activity, for the app's own environment only.
    @ObservationIgnored private var liveActivity: PhoneLiveActivity?
    /// Spotlight and Siri's open tasks, on this iPhone (Settings › Spotlight
    /// and Siri), as the Mac indexes them: after saves pause, at launch, and
    /// as the app goes to the background. None for a review session or a
    /// test, which leave the system's index alone.
    @ObservationIgnored private(set) var spotlight: SpotlightIndex?
    /// Focus's pomodoro, running its rounds and breaks while Focus is on.
    let focus: PhoneFocus

    /// - Parameters:
    ///   - seedsReviewFixture: whether an empty review-session library gets the
    ///     iPhone fixture on bootstrap. Tests that want an empty one say no.
    ///   - calendarDefaults: the calendar's per-device preferences and device ID.
    init(context: ModelContext, sync: ICloudSyncMonitor, libraryID: UUID?,
         settings: AppSettings = AppSettings(), clock: AppClock = .forLaunch(),
         platform: PhonePlatform = .live, seedsReviewFixture: Bool = true,
         calendarDefaults: UserDefaults = ReviewSession.defaults,
         restoresPlacesOverride: Bool? = nil,
         commitContext: @escaping (ModelContext) throws -> Void = { try $0.save() }) {
        let store = Store(context: context, commitContext: commitContext)
        let presence = WorkPresenceHook()
        self.store = store
        chatGPT = ChatGPTConnection(journal: platform.installsProcessHooks ? .local(library: libraryID) : nil,
                                     storage: platform.installsProcessHooks && ReviewSession.identifier == nil ? ChatGPTKeychain() : nil)
        self.settings = settings
        taskSwipes = TaskSwipePreferences(defaults: calendarDefaults)
        self.sync = sync
        // Kept on this device; the tests' environments keep theirs in memory.
        let container = context.container
        let conflicts = SyncConflictLog(isWatching: sync.state.isEnabled,
                                        fileURL: platform.installsProcessHooks ? SyncConflictLog.defaultURL : nil,
                                        store: SyncConflictLog.storeIdentity(of: container))
        syncConflicts = conflicts
        store.willCommit = { [weak conflicts] in conflicts?.willCommit($0) }
        store.didCommit = { [weak conflicts] in conflicts?.didCommit($0) }
        store.stampEdit = { [weak conflicts] in conflicts?.stamp($0) }
        store.savesWhileTyping = sync.state.isEnabled
        sync.onExported = { [weak conflicts] in conflicts?.exported(startedAt: $0, container: container) }
        let unread = OutsideWrites(apartFrom: context, pause: 0)
        sync.onImported = { [weak conflicts, weak store] in
            if let conflicts, conflicts.isWatching { conflicts.readHistory(container) }
            if unread.arrived() { store?.readAgain() }
        }
        let outside = OutsideWrites(apartFrom: context)
        sync.hasNews = { [weak store] in outside.arrived() || store?.awaitsRefresh != false }
        self.clock = clock
        self.libraryID = libraryID
        self.platform = platform
        self.presence = presence
        #if DEBUG
        // Exercise genuine first launch and relaunch in the isolated review store.
        let emptyReview = ReviewSession.identifier != nil && ProcessInfo.processInfo.environment["OpenlistReviewEmpty"] == "1"
        self.seedsReviewFixture = seedsReviewFixture && !emptyReview
        #else
        self.seedsReviewFixture = seedsReviewFixture
        #endif
        self.restoresPlacesOverride = restoresPlacesOverride
        // Before any task changes: it gives the Store this device's ID, the
        // day's planned slots and the default estimate, which completions and
        // work sessions record. An iPhone app is suspended while its user
        // works, so a gap in the clock is no reason to pause.
        // A review session's calendar is the fixture's: the mockups' meetings,
        // never the Mac's or the simulator's own calendars.
        let meetings = self.seedsReviewFixture ? Self.reviewMeetings(defaults: calendarDefaults, now: clock.now) : nil
        calendar = CalendarCoordinator(store: store, defaults: calendarDefaults, externalCalendars: meetings,
                                       presence: WorkPresencePolicy(pausesAfterClockGap: false,
                                                                    adoptsOpenSession: { [presence] session in presence.adopts(session) }))
        navigator = PhoneNavigator()
        navigator.planningClock = { [clock, settings] in (clock.now, settings.calendar) }
        actions = PhoneActions(store: store, settings: settings, calendar: calendar, clock: clock)
        focus = PhoneFocus(calendar: calendar, clock: clock, defaults: calendarDefaults) { [actions] text, failed in
            actions.tray.show(text, icon: failed ? "exclamationmark.circle" : "checkmark.circle",
                              tone: failed ? .danger : .accent, seconds: 5)
        }
        links = PhoneLinkRouter(store: store, navigator: navigator, libraryID: libraryID)
        // The Say tasks control shows when a capture is listening.
        VoiceCapture.listeningChanged = { SayTasksState.set(listening: $0) }
        widgetPublisher = WidgetSnapshotPublisher(store: store, sources: .live(
            calendar: calendar, settings: settings, libraryID: libraryID, isAppActive: platform.isAppActive))
        widgetCommands = WidgetCommandProcessor(store: store, calendar: calendar, publisher: widgetPublisher, actions: actions)
        wire()
    }

    /// A review session's calendar: the fixture's meetings, as the Mac's
    /// review copies have theirs. For the empty states, `OpenlistReviewMeetings`
    /// in the launch environment says `NO`, for no calendar connected (the
    /// device's own, which a review session never connects), or `none`, for a
    /// connected calendar with nothing on it; `links` gives the meetings links
    /// for places, as online meetings have. Nil outside review sessions.
    static func reviewMeetings(defaults: UserDefaults, now: Date,
                               environment: [String: String] = ProcessInfo.processInfo.environment) -> ExternalCalendarSource? {
        guard ReviewSession.identifier != nil else { return nil }
        switch environment["OpenlistReviewMeetings"] {
        case "NO": return nil
        case "none": return ExternalCalendarSource(defaults: defaults, fixtureBusyTimes: [])
        case "crowded": return ExternalCalendarSource(defaults: defaults, fixtureBusyTimes: PhoneFixture.crowdedCalendar(now: now))
        case "links": return ExternalCalendarSource(defaults: defaults, fixtureBusyTimes: PhoneFixture.meetings(now: now, links: true))
        default: return ExternalCalendarSource(defaults: defaults, fixtureBusyTimes: PhoneFixture.meetings(now: now))
        }
    }

    // MARK: Wiring

    private func wire() {
        store.onDidSave = { [weak self] in
            guard let self else { return }
            widgetPublisher.scheduleRefresh()
            calendar.storeDidChange(now: clock.now)
            liveActivity?.sync()
        }
        // An Undo can take away the list or task a screen is on, or bring
        // back the task whose page closed as it went to Trash.
        actions.afterUndo = { [weak self] in
            guard let self else { return }
            let taskExists: (UUID) -> Bool = { [store] in store.block(id: $0).map { $0.isTask && $0.trashID == nil } ?? false }
            navigator.repair(list: { [store] in store.list(id: $0)?.id }, taskExists: taskExists)
            navigator.reopenTrashedPage(taskExists: taskExists)
        }
        store.onEditorBlocksRemoved = { [weak self] ids in
            guard let self else { return }
            navigator.repair(list: { [store] in store.list(id: $0)?.id },
                             taskExists: { [store] in !ids.contains($0) && store.block(id: $0) != nil })
        }
        // The plan and the running session change without a save. Debounced,
        // because one Start or Pause reports several times on its way through.
        calendar.onWidgetStateChange = { [weak self] in
            self?.widgetPublisher.scheduleRefresh()
            self?.liveActivity?.sync()
            // Work recorded or corrected elsewhere (sync) moves Focus's round too.
            self?.focus.sync()
        }
        sync.onRemoteChange = { [weak self] in self?.refreshAfterRemoteChange(hasNews: $0) }
        links.acceptsOtherLibraries = { [weak sync] in sync?.state.isEnabled == true }
        links.unavailable = { [weak self] message in
            self?.tray.show(message, icon: "link", tone: .danger, seconds: 6)
        }
        if platform.installsProcessHooks {
            actions.onFutureReminderSaved = { [weak self] in
                guard let self, self.platform.isAppActive() else { return }
                Task {
                    guard await NotificationService.shared.authorizationStatus() == .notDetermined else { return }
                    _ = await NotificationService.shared.requestAuthorization()
                }
            }
            installNotificationDelegate()
            installWidgetActions()
            liveActivity = PhoneLiveActivity { [weak self] in self }
            presence.adopts = { PhoneLiveActivity.isShowing($0) }
        }
        watchWidgetInputs()
    }

    /// Widget buttons reach the app through the intents' router, installed
    /// first thing: an intent can be what launched the app, and the processor
    /// bootstraps before applying anything.
    private func installWidgetActions() {
        widgetCommands.prepare = { [weak self] in self?.bootstrap() }
        WidgetCommandRouter.handler = { [weak self] command in
            guard let self else { return }
            widgetCommands.handle(command, now: clock.now)
        }
        // Siri and Shortcuts: Add Tasks saves into the library and says so in
        // the tray, with Undo; Say Tasks opens Capture listening.
        TaskIntentHost.library = { [weak self] in
            self?.bootstrap()
            return self?.store
        }
        TaskIntentHost.didAdd = { [weak self] blocks, _ in self?.actions.reportCapture(blocks) }
        TaskIntentHost.open = { [weak self] link in _ = self?.links.receive(link.url) }
    }

    private func installNotificationDelegate() {
        chatGPT.wireNotices(delegate: notificationDelegate, inspectedTask: { [weak self] in
            self?.navigator.visibleRoute.taskID
        }) { [weak self] taskID in
            guard let self else { return }
            bootstrap()
            chatGPT.revealTaskID = taskID
            navigator.show(.handoffs)
        }
        notificationDelegate.onTaskResponse = { [weak self] response in await self?.handleTaskNotification(response) }
        NotificationService.shared.install(delegate: notificationDelegate)
    }

    /// A task notification's click or button (PhoneNotify): a click opens
    /// the task; Done completes it at once, as a widget's tick does; In 1
    /// hour, This evening and Tomorrow move its reminder, and its day when
    /// that changes. Each is a step Undo takes back. A repeating task that
    /// has moved on to its next occurrence, or a task done or gone since,
    /// is left alone. The widgets and the Live Activity have taken the
    /// change by the time it returns, and the system its reminders and
    /// deadline notices, as a button can launch the app in the background
    /// just for this.
    func handleTaskNotification(_ response: TaskNotificationResponse) async {
        bootstrap()
        guard case let .action(action) = response.kind else { return links.openTask(response.taskID) }
        guard let task = store.block(id: response.taskID), task.isTask, !task.isCompleted, !task.isTrashed,
              response.occurrenceID.map({ $0 == task.occurrenceID }) ?? true else { return }
        if action == .done {
            actions.complete([task], settleNow: true)
        } else if let snooze = action.snooze {
            actions.snoozeReminder(task, snooze, remindedAt: response.remindedAt ?? clock.now)
        } else {
            return links.openTask(task.id)
        }
        widgetPublisher.refreshNow(now: clock.now)
        liveActivity?.sync()
        // The snoozed reminder added and a done task's notices taken back
        // before iOS may suspend the app again, for a few seconds at most.
        await store.notifications.waitUntilIdle(timeout: .seconds(4))
        await liveActivity?.settle()
    }

    /// Refreshes the widgets when something they show changes without a save:
    /// the appearance, which the snapshot carries for them, the first weekday
    /// and the calendars.
    private func watchWidgetInputs() {
        withObservationTracking {
            _ = (settings.appearance, settings.firstWeekday, calendar.externalCalendars.revision)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.widgetPublisher.scheduleRefresh()
                self?.watchWidgetInputs()
            }
        }
    }

    // MARK: Launch

    /// Opens the library for use. Runs from `didFinishLaunching`, because a
    /// silent push can launch the app with no scene, and again from the first
    /// scene; only the first call does anything.
    func bootstrap() {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        store.bootstrap()
        if sync.state.isEnabled {
            store.prepareForSync()
        } else if seedsReviewFixture, Self.mayReceiveFixture(store, syncEnabled: sync.state.isEnabled,
                                                              reviewSession: ReviewSession.identifier,
                                                              hasSeeded: settings.hasSeededSampleData) {
            let seeded = PhoneFixture.seed(into: store, settings: settings, now: clock.now)
            #if DEBUG
            ListDocumentFixture.seedIfRequested(into: store, reviewSession: ReviewSession.identifier)
            PhoneFixture.seedInboxHierarchyIfRequested(into: store)
            #endif
            if store.persistenceError == nil {
                settings.hasSeededSampleData = true
                let fixtureSessions = Set(store.workSessions().filter { $0.endedAt == nil }.map(\.id))
                let adopts = presence.adopts
                presence.adopts = { fixtureSessions.contains($0.id) || adopts($0) }
                if let seeded, let session = seeded.workSession { actions.adoptStart(of: session, task: seeded.draftOKRs) }
            }
        }
        store.refreshAllReminders()
        if syncConflicts.isWatching { syncConflicts.readHistory(store.context.container) }
        navigator.inboxListID = store.inboxList()?.id
        settleWelcome()
        watchFirstImportForWelcome()
        sync.checkAccount()
        if sync.state.isEnabled { platform.registerForRemoteNotifications() }
        // A pinned clock stops the calendar's own ticks, which read the system clock.
        calendar.bootstrap(now: clock.now, monitorsEnabled: platform.runsCalendarClock && !clock.isPinned)
        // Only now is the work in hand known: a sync before would end the
        // activity of work still running.
        liveActivity?.isReady = true
        // Focus as the last run left it, once the work it was on is known.
        focus.restore()
        // After the calendar, so the first snapshot has the day's plan.
        widgetPublisher.refreshNow(now: clock.now)
        store.connectHandoffs(chatGPT)
        links.storeReady()
        if platform.installsProcessHooks { TaskIntentHost.listsChanged() }
        #if DEBUG
        if platform.installsProcessHooks { NotificationService.shared.postReviewNotification(from: store) }
        #endif
        if platform.installsProcessHooks {
            // Taps the extension queued while the app wasn't running.
            WidgetCommandProcessor.adoptEarlierQueue()
            widgetCommands.listenForSignals()
        }
        widgetCommands.drainQueue(now: clock.now)
        takeSharedCaptures()
        liveActivity?.sync()
        if platform.installsProcessHooks, ReviewSession.identifier == nil {
            spotlight = SpotlightIndex(store: store, settings: settings)
            spotlight?.start()
        }
        #if DEBUG
        openLaunchRoute()
        #endif
    }

    /// First launch (`PhoneWelcome`) once, on a library that's new: nothing
    /// in it but the Inbox. Not while iCloud's first import may still bring
    /// the library in (a new device, a reinstall): that's decided once the
    /// import has finished, or at once with iCloud off or unavailable. A
    /// library that holds something never needs it, then or later, and
    /// lists or tasks arriving while it's up put it away. `awaitingImport`
    /// stands in for the sync state's, for tests.
    func settleWelcome(awaitingImport: Bool? = nil) {
        guard !settings.hasWelcomed else { return }
        guard Self.isNewLibrary(store) else {
            settings.hasWelcomed = true
            showsWelcome = false
            return
        }
        guard !(awaitingImport ?? sync.state.isAwaitingFirstImport) else { return }
        showsWelcome = true
    }

    /// Settles First launch again each time the first import's state turns,
    /// until it's had its turn.
    private func watchFirstImportForWelcome() {
        guard !settings.hasWelcomed else { return }
        withObservationTracking {
            _ = sync.state.isAwaitingFirstImport
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.settleWelcome()
                self?.watchFirstImportForWelcome()
            }
        }
    }

    /// Nothing in the library but the Inbox.
    static func isNewLibrary(_ store: Store) -> Bool {
        store.allLists(includeArchived: true, includeWaitingMeetings: true).allSatisfy(\.isSystemInbox)
            && (try? store.context.fetchCount(FetchDescriptor<Block>())) == 0
    }

    /// Only the standard editor can save a real first task. Cancelling it
    /// leaves an empty Today and the introduction stays dismissed.
    func finishWelcome(addingTask: Bool = false) {
        guard showsWelcome else { return }
        settings.hasWelcomed = true
        navigator.show(.today)
        showsWelcome = false
        if addingTask { navigator.open(.capture(navigator.captureRequest)) }
    }

    /// The Mac's rule for sample data: only an isolated review session's
    /// library, iCloud off, never seeded before, with nothing in it but the
    /// Inbox. Seeding anywhere CloudKit may still be importing would upload
    /// a copy from every device.
    static func mayReceiveFixture(_ store: Store, syncEnabled: Bool, reviewSession: String?, hasSeeded: Bool) -> Bool {
        guard !syncEnabled, reviewSession != nil, !hasSeeded else { return false }
        return isNewLibrary(store)
    }

    #if DEBUG
    /// A review session's `OpenlistOpenRoute`: the screen to open at launch,
    /// for screenshots and UI tests. A place ("today", "lists", "calendar",
    /// "timeline" for Calendar's hours, "inbox"),
    /// a modal ("settings", "trash", "capture", "voice", "working", "triage",
    /// "triage:undated"), "welcome" (First launch), "all-done[:last]" (Today with its
    /// tasks done, or all but the last), "activity", "find:#travel", or a list or task by
    /// its title ("list:Weekend in Kyoto", "task:Draft Q3 OKRs").
    /// `OpenlistShowTray` puts its text in the tray, with Undo, for a
    /// screenshot of it.
    private func openLaunchRoute(_ environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard ReviewSession.identifier != nil else { return }
        if let text = environment["OpenlistShowTray"], !text.isEmpty {
            tray.show(text, seconds: 600, action: {})
        }
        guard let value = environment["OpenlistOpenRoute"], !value.isEmpty else { return }
        let parts = value.split(separator: ":", maxSplits: 1).map(String.init)
        let name = parts.count > 1 ? parts[1] : ""
        switch parts[0] {
        case "today": navigator.show(.today)
        case "calendar": navigator.show(.calendar)
        case "timeline": navigator.show(.timeline)
        case "activity": navigator.show(.activity)
        case "week", "month", "someday": navigator.openUpcoming(PlanningPeriod(rawValue: parts[0]) ?? .week)
        case "inbox": navigator.show(.inbox)
        case "triage": navigator.show(.triage(TriageMode(rawValue: name) ?? .inbox))
        case "lists": navigator.show(.lists)
        case "find": navigator.show(.find(name))
        case "settings": navigator.open(.settings)
        case "trash": navigator.open(.trash)
        case "working": navigator.show(.working)
        case "capture": navigator.open(.capture(CaptureRequest()))
        case "voice": navigator.open(.capture(CaptureRequest(listens: true)))
        // First launch, over whatever library the session has.
        case "welcome": showsWelcome = true
        case "all-done":
            // Today with everything on it done (`PhoneAllDone`), the work
            // under way stopped; "all-done:last" leaves its last task to tick.
            calendar.stopWorking(now: clock.now)
            calendar.dismissResume()
            let today = TodayTasks(tasks: store.tasksInOutlineOrder(), now: clock.now, calendar: settings.calendar)
            let open = today.main + today.tonight
            for task in name == "last" ? open.dropLast() : open[...] { store.complete(task, now: clock.now) }
            navigator.show(.today)
        case "conflict":
            // "Changed on two devices", offered on Today (MacStates).
            syncConflicts.addReviewConflict(store: store, now: clock.now, calendar: settings.calendar)
            navigator.show(.today)
        case "list":
            if let list = store.allLists(includeArchived: true, includeWaitingMeetings: true).first(where: { $0.displayTitle == name }) {
                navigator.show(list.isSystemInbox ? .inbox : .list(list.id))
            }
        case "task":
            let kind = BlockKind.task.rawValue
            let tasks = (try? store.context.fetch(FetchDescriptor<Block>(
                predicate: #Predicate { $0.kindRaw == kind && $0.text == name }))) ?? []
            if let task = tasks.first(where: { store.block(id: $0.id) != nil }) {
                navigator.show(.taskDetail(task.id), in: store.resolvedListID(task.listID))
            }
        default: break
        }
    }
    #endif

    // MARK: Sync

    /// Merges another device's changes in, as the Mac does after each import:
    /// system records reconciled (a second Inbox becomes an alias of the
    /// first), reminders, plan and widgets refreshed, and screens on something
    /// that's gone or merged moved on. With no news, only this app has
    /// written since the last time and its saves did the rest, so only the
    /// screens are checked.
    func refreshAfterRemoteChange(hasNews: Bool = true) {
        guard hasBootstrapped else { return }
        if hasNews {
            remoteChangeCount += 1
            store.context.processPendingChanges()
            // An account change can empty the local mirror; only bootstrap makes
            // an Inbox, and it's a no-op while one exists.
            if store.inboxList() == nil || store.defaultSection() == nil { store.bootstrap() }
            // Its save refreshes reminders and the calendar, so neither needs a
            // second pass here; if it failed, the calendar still takes what came in.
            store.prepareForSync()
            // Imports don't emit local capture events. Retire work for
            // changed tasks without classifying the incoming titles.
            if chatGPT.hasWork { chatGPT.reconcileWorkspace?() }
            if store.awaitsRefresh { calendar.storeDidChange(now: clock.now) }
            // A synced Inbox from another device can win the merge and take over.
            navigator.inboxListID = store.inboxList()?.id
            widgetPublisher.refreshNow(now: clock.now)
        } else {
            // Work under way saves each minute and tells no one: the Live
            // Activity goes on to its next round from here.
            liveActivity?.sync()
        }
        // The library arriving puts First launch away, for good.
        settleWelcome()
        let shown = navigator.visibleRoute
        navigator.repair(list: { [store] in store.list(id: $0)?.id },
                         taskExists: { [store] in store.block(id: $0).map { $0.isTask && $0.trashID == nil } ?? false })
        // A page that closed under the user says why, rather than a merged
        // list's, which follows the list it merged into.
        if navigator.visibleRoute != shown, let gone = removedPage(shown) {
            tray.show("The \(gone) you had open was removed on another device.", icon: "icloud", tone: .neutral, seconds: 5)
        }
    }

    /// What `route` showed, if that's gone from the library: "task" or "list".
    private func removedPage(_ route: PhoneRoute) -> String? {
        switch route {
        case let .taskDetail(id), let .taskHistory(id):
            store.block(id: id).map { $0.isTask && $0.trashID == nil } == true ? nil : "task"
        case let .list(id):
            store.list(id: id) == nil ? "list" : nil
        default:
            nil
        }
    }

    // MARK: Scene phases

    /// The app's appearance changed: the Focus card on the Lock Screen takes it.
    func appearanceChanged() {
        liveActivity?.sync()
    }

    /// The scene came to the front: reminders reconciled with the system's,
    /// widget taps made while suspended applied, and the snapshot refreshed.
    /// (The sync monitor checks the account and imports on its own.)
    func sceneBecameActive() {
        if hasShownWindow { links.windowReady(true) }
        guard hasBootstrapped else { return }
        store.refreshAllReminders()
        NotificationService.shared.reminders.refresh()
        widgetCommands.drainQueue(now: clock.now)
        takeSharedCaptures()
        widgetPublisher.refreshNow(now: clock.now)
        liveActivity?.sync()
        // A phase that ended while the app was away is only read again.
        focus.sync()
    }

    /// What the Share sheet's Add to Openlist (`PhoneShare`) left while the
    /// app was away, filed as typed capture files it: into the list its
    /// chip chose, else the one an `@` in the words names, else the Inbox;
    /// on the day its chip chose (a day typed in the words wins over the
    /// chip's Someday), with labels and the rest from the words, and the
    /// page kept as where it came from. One tray, with Undo, says it. Each
    /// share leaves the queue only once its task is saved, so one that
    /// couldn't be, or wasn't reached before the app was ended, waits for
    /// the next time.
    func takeSharedCaptures(container: URL? = AppGroup.containerURL) {
        let shared = SharedCaptures.pending(container: container)
        guard !shared.isEmpty else { return }
        let open = store.allLists().filter { !$0.isEffectivelyArchived }
        let lists = open.map { ($0.id, $0.displayTitle) }
        let calendar = settings.calendar
        var saved: [Block] = []
        for capture in shared {
            // An older share has its link only as the note.
            let link = capture.url ?? URL(string: capture.note.trimmingCharacters(in: .whitespacesAndNewlines))
                .flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
            // A link alone goes by its address.
            let words = capture.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let parse = CaptureParse(words.isEmpty ? (link?.absoluteString ?? capture.note) : words,
                                     parsesDates: settings.parsesNaturalLanguageDates, reference: capture.sharedAt, lists: lists)
            let typedDay = parse.snapshot().date != nil
            var snapshot = Self.sharedDay(capture.day, typedDay: typedDay, sharedAt: capture.sharedAt, calendar: calendar)
                .snapshot(parse, defaultDay: nil, calendar: calendar)
            if !words.isEmpty, capture.note != link?.absoluteString { snapshot.note = capture.note }
            snapshot.source = .shareSheet(title: capture.pageTitle, url: link)
            // One with nothing to file goes; one that couldn't be saved stays.
            guard !snapshot.title.isEmpty else {
                try? SharedCaptures.remove([capture.id], container: container)
                continue
            }
            let chosen = capture.listID.flatMap { id in open.first { $0.id == id }?.id }
            guard let task = try? store.saveCapture(snapshot, destinationID: chosen ?? parse.listID ?? store.inboxList()?.id,
                                                   calendar: calendar) else { continue }
            saved.append(task)
            // Saved: out of the queue now, not before.
            try? SharedCaptures.remove([capture.id], container: container)
        }
        actions.reportCapture(saved)
    }

    /// The share sheet's day chip as Capture's choice, counted from when it
    /// was shared: none from an older share, and its Someday giving way to a
    /// day typed in the words.
    static func sharedDay(_ day: SharedCapture.Day?, typedDay: Bool, sharedAt: Date, calendar: Calendar) -> CaptureDueDate {
        let today = calendar.startOfDay(for: sharedAt)
        switch day {
        case nil: return .automatic
        case .someday: return typedDay ? .automatic : .someday
        case .today: return .chosen(today, includesTime: false)
        case .tonight: return .evening(today)
        case .tomorrow: return .chosen(calendar.date(byAdding: .day, value: 1, to: today) ?? today, includesTime: false)
        case .nextWeek: return .chosen(TaskWhen.nextWeekDay(from: sharedAt, calendar: calendar), includesTime: false)
        }
    }

    /// The scene is leaving the front. iOS may suspend or end the app without
    /// asking, so whatever shows as done or edited is saved now: drafts are
    /// committed, dwelling completions written and the store saved, with
    /// background time to finish reminders. Going to the background also
    /// writes the widget snapshot at once.
    func sceneWillResignActive(toBackground: Bool) {
        chatGPT.checkpoint()
        commitDrafts()
        actions.settleAll()
        guard hasBootstrapped else { return }
        // Openlist never listens in the background (Capture stops as the
        // scene leaves the foreground), so the Say tasks control stops
        // showing Listening, whatever was left behind.
        if toBackground { SayTasksState.set(listening: false) }
        if toBackground {
            saveWithBackgroundTime()
            widgetPublisher.refreshNow(now: clock.now)
        } else if store.context.hasChanges {
            // Only on the way to the background is an empty save worth its
            // reminder and widget refresh.
            store.save()
        }
    }

    private func commitDrafts() {
        NotificationCenter.default.post(name: .commitPendingEditorDrafts, object: nil)
    }

    /// Returns once the save begun on the way to the background has
    /// finished and handed its background time back; tests await this
    /// rather than poll for a while.
    func backgroundSaveFinished() async {
        await pendingSave?.value
    }

    private func saveWithBackgroundTime() {
        let end = platform.beginBackgroundTask("Openlist save") { [weak self] in self?.pendingSave?.cancel() }
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            defer { end() }
            guard let self else { return }
            do {
                try await TerminationDrain.run(
                    commitDrafts: { self.commitDrafts() },
                    persist: { try self.store.persistChanges() },
                    wait: { await NotificationService.shared.reminders.drainForTermination() },
                    hasPendingWork: { NotificationService.shared.reminders.isRefreshing },
                    finish: {})
            } catch {
                store.persistenceError = "Couldn’t save your latest changes. \(error.localizedDescription)"
            }
            // In the same background time: Spotlight brought up to what was
            // saved, unless that time ran out or a newer save took over.
            guard !Task.isCancelled else { return }
            await spotlight?.flushed()
        }
    }

    // MARK: Restoring

    /// The window is on screen: the place its scene saved is put back, unless
    /// something (a launch route) already moved the phone, then links that
    /// came meanwhile open on top of it. Review sessions start where their
    /// launch variables say, unless `OpenlistRestoresPlace=1` asks to check
    /// restoring.
    @discardableResult
    func windowAppeared(restoring saved: Data?) -> Data? {
        var migrated: Data?
        if !hasShownWindow, let saved, restoresPlaces, navigator.isAtLaunch,
           let kept = Self.readSavedPlace(saved, library: placeScope) {
            bootstrap()
            navigator.restore(kept.place, today: settings.calendar.startOfDay(for: now),
                              hasWork: PhoneWork(env: self, now: now).task != nil)
            navigator.repair(list: { [store] in store.list(id: $0)?.id },
                             taskExists: { [store] in store.block(id: $0).map { $0.isTask && $0.trashID == nil } ?? false })
            // Rewrite even when restoring the launch place produces no change
            // notification. Save the repaired place, not the original paths.
            if kept.legacy { migrated = savedPlace(navigator.place) }
        }
        hasShownWindow = true
        links.windowReady(true)
        return migrated
    }

    /// The place for the scene to keep, with the library it's a place in.
    /// The system keeps a scene's place for the app, not for a library: a
    /// place in another library (one replaced since, or another review
    /// session's) isn't put back, as its stacks would name other lists.
    func savedPlace(_ place: PhoneNavigator.Place) -> Data? {
        try? JSONEncoder().encode(SavedPlace(library: placeScope, place: place))
    }

    private struct SavedPlace: Codable {
        var library: String
        var place: PhoneNavigator.Place
    }

    /// Before places carried a library, iOS had one fixed store and saved a
    /// bare Place in the scene. Keep its draft and navigation on upgrade, then
    /// scope it to the open library. A scoped place from another library must
    /// never be treated as legacy.
    static func readSavedPlace(_ data: Data, library: String) -> (place: PhoneNavigator.Place, legacy: Bool)? {
        let decoder = JSONDecoder()
        if let kept = try? decoder.decode(SavedPlace.self, from: data) {
            return kept.library == library ? (kept.place, false) : nil
        }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              object["library"] == nil, object["place"] == nil,
              let tab = object["tab"] as? String,
              ["today", "inbox", "lists", "work", "calendar"].contains(tab) else { return nil }
        guard let place = try? decoder.decode(PhoneNavigator.Place.self, from: data) else { return nil }
        return (place, true)
    }

    /// This library's identity, and the review session's, which can share
    /// an app with others before it.
    private var placeScope: String {
        [libraryID?.uuidString, ReviewSession.identifier].compactMap(\.self).joined(separator: " ")
    }

    private var restoresPlaces: Bool {
        if let restoresPlacesOverride { return restoresPlacesOverride }
        guard ReviewSession.identifier != nil else { return true }
        #if DEBUG
        return ProcessInfo.processInfo.environment["OpenlistRestoresPlace"] == "1"
        #else
        return false
        #endif
    }

    /// A screen's name, as its back link and VoiceOver say it.
    func title(of route: PhoneRoute) -> String {
        switch route {
        case .today: "Today"
        case .calendar, .timeline: "Calendar"
        case .activity: "Activity"
        case .handoffs: "Handoffs"
        case .upcoming: "Upcoming"
        case let .taskDetail(id): store.block(id: id)?.displayTitle ?? "Task"
        case .taskHistory: "History"
        case .inbox: "Inbox"
        case .triage: "Inbox"
        case .lists: "Lists"
        case let .list(id): store.list(id: id)?.displayTitle ?? "List"
        case .find: "Find"
        case .settings: "Settings"
        case .trash: "Trash"
        case .planHours: "Working hours"
        case let .settingsPage(page): page.title
        case .working: "Focus"
        case .capture: "New task"
        }
    }

    /// What `route`'s back link says: the screen under it.
    func backTitle(for route: PhoneRoute) -> String { title(of: navigator.screen(below: route)) }

    // MARK: Links

    /// Opens an openlist:// URL, and returns whether it was one.
    @discardableResult
    func openLink(_ url: URL) -> Bool { links.receive(url) }
}

/// The work-presence answer the calendar asks at bootstrap, which the
/// environment can change after the coordinator is made.
@MainActor
private final class WorkPresenceHook {
    var adopts: (WorkSession) -> Bool = { _ in false }
}
