//
//  AppEnvironment.swift
//  openlist
//

import AppKit
import Foundation
import Observation
import SwiftData
import SwiftUI
import UserNotifications

/// The objects every view needs, created once and injected into all scenes.
@Observable
@MainActor
final class AppEnvironment {
    let store: Store
    let navigator: Navigator
    let reminderNavigation: ReminderNavigation
    let localLinks: LocalLinkNavigation
    let settings: AppSettings
    let sync: ICloudSyncMonitor
    let calendar: CalendarCoordinator
    /// The day it is, for rows and counts that change only with it.
    let day = NXCurrentDay()
    let mcp: MCPIntegration
    let chatGPT: ChatGPTConnection
    #if canImport(OpenlistMCP)
    let dotHandoffs: DotMCPService
    #endif
    /// Edits another device's wrote over, and those not yet gone up to iCloud.
    let syncConflicts: SyncConflictLog
    /// Open tasks in Spotlight and Siri, while Settings says so.
    @ObservationIgnored private(set) lazy var spotlight = SpotlightIndex(store: store, settings: settings)
    let workbench: Workbench
    /// Tasks handed to coding agents, in beta (`Handoffs`).
    let handoffs: HandoffCenter
    let libraryMaintenance: LibraryMaintenance?
    /// Takes widget clicks to their screen once the library and window are ready.
    let widgetLinks: WidgetLinkRouter
    /// Keeps the widget's shared snapshot up to date.
    private let widgetPublisher: WidgetSnapshotPublisher
    /// Applies widget buttons: ticking tasks off and the work timer.
    private let widgetCommands: WidgetCommandProcessor
    /// Retained so the notification centre keeps a live delegate.
    private let notificationDelegate = NotificationDelegate()
    let calendarNotifications: CalendarNotificationBridge
    private var hasBootstrapped = false
    @ObservationIgnored private var notificationActivityObserver: NSObjectProtocol?
    @ObservationIgnored private var terminationObserver: NSObjectProtocol?
    @ObservationIgnored private var derivedRecoveryTask: Task<Void, Never>?

    var templateCopyRequest: TemplateCopyRequest?

    /// A command awaiting pickup by the focused document view.
    var pendingCommand: EditorCommand?
    /// Bumped to make the focused document re-read `pendingCommand` even when
    /// the same command is issued twice in a row.
    private(set) var commandToken: Int = 0

    /// A list awaiting the user's confirmation before deletion. Every delete
    /// affordance routes through ``requestDeleteList(_:)`` so the preference is
    /// honoured everywhere rather than only in the sidebar.
    var listPendingDeletion: TaskList?
    var listPendingMove: TaskList?
    /// Format ▸ Add Link…'s question, for the window's link sheet.
    var linkPrompt: LinkPrompt?
    /// File ▸ Empty Trash… asks first, as Trash's Hold to Empty Trash does.
    var confirmsEmptyingTrash = false

    /// Which picker the details card should pop open, set by ⇧⌘L.
    var requestedPicker: NXDetailsPicker?

    /// The document menu commands apply to: the list document on show, which
    /// claims it, or `nil` on the other screens, whose targets are the
    /// workbench's.
    var activeDocument: DocumentContext?

    /// Whether the main window is key. The Task menu acts on that window's
    /// rows, so it stays off while Quick Add or the menu bar's popover has
    /// the keyboard.
    var isMainWindowKey = false
    /// Whether a sheet is up over the main window, waiting on an answer: the
    /// menu items that act on the window stand down under it.
    var mainWindowHasSheet = false

    /// Opens the main window again if it was closed, and Keyboard Shortcuts'.
    /// The app's commands install them as the app starts, a launch with no
    /// window included.
    @ObservationIgnored var openMainWindow: () -> Void = {}
    @ObservationIgnored var showShortcuts: () -> Void = {}
    /// Whether Keyboard Shortcuts is open, which Help names Show or Hide.
    var isShowingShortcuts = false

    /// `makeHandoffs` lets checks keep agents, and the folder shared with them, to themselves.
    init(context: ModelContext, sync: ICloudSyncMonitor,
         libraryID: UUID? = nil, libraryStorage: LibraryRestoreStorage? = nil, libraryStartup: LibraryRestoreStorage.Startup? = nil,
         makeHandoffs: ((Store, AppSettings, Workbench) -> HandoffCenter)? = nil) {
        let store = Store(context: context)
        let settings = AppSettings()
        self.store = store
        chatGPT = ChatGPTConnection(journal: .local(library: libraryID))
        #if canImport(OpenlistMCP)
        dotHandoffs = DotMCPService(connection: chatGPT)
        #endif
        self.settings = settings
        self.sync = sync
        if let libraryStorage, let libraryStartup {
            libraryMaintenance = LibraryMaintenance(store: store, storage: libraryStorage, startup: libraryStartup)
        } else {
            libraryMaintenance = nil
        }
        calendar = CalendarCoordinator(store: store, externalCalendars: Self.reviewMeetings(), presence: Self.reviewPresence())
        // What agents changed and what a sync replaced are kept in files of
        // their own. A restored copy, which has the original library's identity,
        // keeps its two beside its store, and the original's wait for the
        // return to it.
        let restoredFolder = libraryStartup.flatMap { $0.isLocalRestore ? $0.storeURL.deletingLastPathComponent() : nil }
        mcp = MCPIntegration(store: store, settings: settings,
                             agentChangesURL: restoredFolder?.appendingPathComponent("AgentChanges.json") ?? AgentChangeLog.defaultURL)
        let container = context.container
        let conflicts = SyncConflictLog(isWatching: sync.state.isEnabled,
                                        fileURL: restoredFolder?.appendingPathComponent("SyncConflicts.json") ?? SyncConflictLog.defaultURL,
                                        store: SyncConflictLog.storeIdentity(of: container))
        syncConflicts = conflicts
        store.willCommit = { [weak conflicts] in conflicts?.willCommit($0) }
        store.didCommit = { [weak conflicts] in conflicts?.didCommit($0) }
        store.stampEdit = { [weak conflicts] in conflicts?.stamp($0) }
        store.savesWhileTyping = sync.state.isEnabled
        sync.onExported = { [weak conflicts] in conflicts?.exported(startedAt: $0, container: container) }
        let unread = OutsideWrites(apartFrom: context, pause: 0)
        sync.onImported = { [weak conflicts, weak store, weak mcp] in
            if let conflicts, conflicts.isWatching { conflicts.readHistory(container) }
            guard unread.arrived() else { return }
            store?.readAgain()
            #if canImport(OpenlistMCP)
            // A remote reschedule may produce no local save. Recompute the
            // next overdue boundary without treating the import as a capture.
            mcp?.libraryChanged()
            #endif
        }
        let outside = OutsideWrites(apartFrom: context)
        sync.hasNews = { [weak store] in outside.arrived() || store?.awaitsRefresh != false }
        mcp.calendar = MCPCalendarBridge(calendar: calendar, settings: settings)
        navigator = Navigator(defaults: ReviewSession.defaults)
        reminderNavigation = ReminderNavigation(navigator: navigator)
        localLinks = LocalLinkNavigation(libraryID: libraryID, navigator: navigator)
        // The Say tasks control shows when a capture is listening.
        VoiceCapture.listeningChanged = { SayTasksState.set(listening: $0) }
        widgetPublisher = WidgetSnapshotPublisher(store: store,
            sources: .live(calendar: calendar, settings: settings, libraryID: libraryID))
        workbench = Workbench(store: store, navigator: navigator, settings: settings, calendar: calendar,
                              defaults: ReviewSession.defaults, restoresSidebar: Self.restoresPlace)
        // As the two above, a restored copy's beside its store.
        handoffs = makeHandoffs?(store, settings, workbench)
            ?? HandoffCenter(store: store, settings: settings, workbench: workbench,
                             fileURL: restoredFolder?.appendingPathComponent("Handoffs.json") ?? HandoffCenter.defaultURL)
        calendarNotifications = CalendarNotificationBridge(store: store, calendar: calendar, workbench: workbench)
        widgetLinks = WidgetLinkRouter(store: store, navigator: navigator, screens: workbench)
        widgetCommands = WidgetCommandProcessor(store: store, calendar: calendar, publisher: widgetPublisher, actions: workbench)
        assert(WidgetLink.scheme == LocalLink.scheme, "Widget links and item links share the app's URL scheme")

        calendar.onNudgesChanged = { [weak calendarNotifications] in calendarNotifications?.update() }
        workbench.onScheduleReminders = { [weak store] ids in
            // Quick Add is a nonactivating panel, but still accepts keyboard
            // input while its key window is open over another app.
            guard (NSApp.isActive || NSApp.keyWindow?.isKeyWindow == true),
                  let store, store.persistenceError == nil else { return }
            let recovery = NotificationService.shared.reminders
            guard recovery.libraryReadError == nil,
                  ids.contains(where: { id in
                      guard let task = store.block(id: id),
                            let intent = recovery.intents[id], intent.isEligible(at: .now) else { return false }
                      return intent.date == (task.reminderAt ?? (task.includesTime ? task.dueDate : nil))
                  }) else { return }
            Task {
                guard await NotificationService.shared.authorizationStatus() == .notDetermined else { return }
                _ = await NotificationService.shared.requestAuthorization()
            }
        }
        // The plan and the running session change without a save. Debounced,
        // because one Start or Pause reports several times on its way through.
        // Focus reads the work again too, once the change has settled.
        calendar.onWidgetStateChange = { [weak widgetPublisher, weak workbench] in
            widgetPublisher?.scheduleRefresh()
            workbench?.scheduleFocusSync()
        }

        store.onLabelsMerged = { [weak navigator] sourceID, destinationID in
            navigator?.retargetLabel(from: sourceID, to: destinationID)
        }
        store.onEditorBlocksRemoved = { [weak self] ids in
            guard let self else { return }
            navigator.selection.subtract(ids)
            if let taskID = navigator.openTaskID, ids.contains(taskID) {
                requestedPicker = nil
                navigator.closeTask()
            }
        }
        handoffs.direct = chatGPT
        chatGPT.onActivityChange = { NXMenuBarItem.shared.storeDidChange() }
        handoffs.isAwaitingReview = { [weak mcp] in mcp?.agentChanges.change(for: $0) != nil }
        handoffs.onChange = { NXMenuBarItem.shared.storeDidChange() }
        workbench.handoffs = handoffs
        store.onDidSave = { [weak widgetPublisher, weak calendar, weak handoffs] in
            widgetPublisher?.scheduleRefresh()
            calendar?.storeDidChange()
            handoffs?.libraryChanged()
            NXMenuBarItem.shared.storeDidChange()
        }
        sync.onRemoteChange = { [weak self] in self?.refreshAfterRemoteChange(hasNews: $0) }
        installNotificationDelegate()
        installWidgetActions()
        installArrivals()
        notificationActivityObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.store.refreshAllReminders()
                    NotificationService.shared.reminders.refresh()
                    if self?.hasBootstrapped == true {
                        self?.widgetCommands.drainQueue()
                        self?.handoffs.didBecomeActive()
                    }
                }
            }
        watchWidgetInputs()
    }

    /// Lets widget buttons and links reach the app. The command handler goes
    /// in first thing, because an intent can be what launched the app: App.init
    /// builds the environment, and the processor bootstraps before applying
    /// anything.
    private func installWidgetActions() {
        widgetCommands.prepare = { [weak self] in self?.bootstrap() }
        WidgetCommandRouter.handler = { [weak widgetCommands] command in widgetCommands?.handle(command) }
        // Quick Add floats over the app in front. The link may have made
        // Openlist active; the card gives focus back as it closes.
        // Say Tasks (the control, Siri, the Quick Add widget's mic) listens in
        // the voice panel instead, over the app in front.
        widgetLinks.capture = { [weak self] request in
            guard request.listens, let self else { return QuickCapturePanel.shared.showFromWidget(request) }
            var destination = VoicePanel.anywhere(self)
            if let list = self.store.list(id: request.listID), !list.isEffectivelyArchived { destination.listID = list.id }
            destination.forToday = destination.forToday || request.dueToday
            VoicePanel.shared.start(.click, destination: destination)
        }
        widgetLinks.activate = { NSApp.activate(ignoringOtherApps: true) }
        widgetLinks.unavailable = { [weak localLinks] in localLinks?.error = .targetUnavailable }
        // Siri and Shortcuts: Add Tasks saves into the library and takes the
        // tasks in as the window's capture does; Say Tasks opens the voice card listening.
        TaskIntentHost.library = { [weak self] in
            self?.bootstrap()
            return self?.store
        }
        TaskIntentHost.didAdd = { [weak self] blocks, opened in self?.workbench.didAddSpoken(blocks, opened: opened) }
        TaskIntentHost.open = { [weak self] link in _ = self?.openLink(link.url) }
    }

    /// Lets everything that arrives from outside the window, a link, a
    /// reminder or a calendar nudge, clear the way first, and open the main
    /// window when it was closed, through the opener the commands install.
    private func installArrivals() {
        widgetLinks.prepare = { [weak self] in self?.prepareForArrival() }
        localLinks.prepare = { [weak self] in self?.prepareForArrival() }
        reminderNavigation.prepare = { [weak self] in self?.prepareForArrival() }
        calendarNotifications.prepare = { [weak self] in self?.prepareForArrival() }
        reminderNavigation.openMainWindow = { [weak self] in self?.openMainWindow() }
        calendarNotifications.openMainWindow = { [weak self] in self?.openMainWindow() }
    }

    /// Clears the window for something arriving from outside it, so it lands
    /// where it can be seen and takes the keys: ⌘K closes, capture puts its
    /// draft aside as a click away does, and a sheet waiting on an answer
    /// goes, as its Cancel would.
    func prepareForArrival() {
        navigator.isSearchOpen = false
        workbench.endGoChord()
        templateCopyRequest = nil
        listPendingMove = nil
        listPendingDeletion = nil
        linkPrompt = nil
        confirmsEmptyingTrash = false
    }

    /// Whether the window opens where this Mac left it. Review fixtures open
    /// on Today, as their screenshots expect, unless OpenlistRestoresPlace=1
    /// asks a debug build to restore, to check the restore itself.
    static var restoresPlace: Bool {
        guard ReviewSession.identifier != nil else { return true }
        #if DEBUG
        return ProcessInfo.processInfo.environment["OpenlistRestoresPlace"] == "1"
        #else
        return false
        #endif
    }

    /// A review session's calendar: the sample meetings, as the iPhone's
    /// review session has its fixture's, never the Mac's own calendars. For
    /// the empty states, OpenlistReviewMeetings in the copy's Info.plist can
    /// say NO, for no calendar connected, or "none", for a connected calendar
    /// with nothing on it; "long" gives a day of meetings from early morning
    /// to late evening. Nil outside review sessions.
    private static func reviewMeetings() -> ExternalCalendarSource? {
        guard ReviewSession.identifier != nil else { return nil }
        switch Bundle.main.object(forInfoDictionaryKey: "OpenlistReviewMeetings") {
        case let on as Bool where !on: return nil
        case let value as String where value == "none": return ExternalCalendarSource(fixtureBusyTimes: [])
        case let value as String where value == "long":
            return ExternalCalendarSource(fixtureBusyTimes: SampleData.longDayMeetings(now: .now))
        case let value as String where value == "week":
            return ExternalCalendarSource(fixtureBusyTimes: SampleData.weekMeetings(now: .now))
        case let value as String where value == "crowded":
            return ExternalCalendarSource(fixtureBusyTimes: SampleData.crowdedWeekMeetings(now: .now))
        default: return ExternalCalendarSource(fixtureBusyTimes: SampleData.meetings(now: .now))
        }
    }

    /// A review session pinned to a fixture's moment (`ReviewClock`) opens on
    /// that moment at every launch, so the work the sample left under way
    /// carries on, as the phone's review session carries on its fixture's,
    /// rather than being paused as work this Mac stopped watching.
    private static func reviewPresence() -> WorkPresencePolicy {
        guard ReviewSession.identifier != nil, ReviewClock.isPinned else { return .pausesWhenUnobserved }
        return WorkPresencePolicy(adoptsOpenSession: { _ in true })
    }

    #if DEBUG
    /// A review session's `OpenlistOpenRoute`, as the iPhone's: what a launch
    /// opens on, so a screenshot needs no keystrokes or Accessibility access
    /// (Tools/capture-screens.sh). A screen ("inbox", "today", "calendar",
    /// "lists", "week", "month", "someday", "done", "activity", "trash",
    /// "settings"), "list:<title>", "task:<title>" (its list with the task's
    /// details), "search:<query>", "actions" (⌘K with nothing typed),
    /// "new-task:<typed>" (Today's new-task row with the words in it),
    /// "quick-add", or "agent-review[:expanded]" (an agent's changes on Today).
    private func openLaunchRoute(_ environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard ReviewSession.identifier != nil, let value = environment["OpenlistOpenRoute"], !value.isEmpty else { return }
        let parts = value.split(separator: ":", maxSplits: 1).map(String.init)
        let name = parts.count > 1 ? parts[1] : ""
        let screens: [String: AppRoute] = ["inbox": .inbox, "today": .today, "calendar": .calendar, "lists": .lists,
                                           "week": .thisWeek, "month": .thisMonth,
                                           "someday": .someday, "done": .done, "activity": .activity, "trash": .trash,
                                           "settings": .settings]
        // Settings opens its window once the main window, which opens it, is up.
        if parts[0] == "settings" { return Self.later(1) { [workbench] in workbench.go(.settings) } }
        if parts[0] == "today", name == "schedule" { workbench.showsTodaySchedule = true }
        if parts[0] == "calendar" {
            workbench.calendarDisplay = CalendarDisplay.allCases.first { $0.rawValue.lowercased() == name } ?? .week
        }
        if let route = screens[parts[0]] { return workbench.go(route) }
        switch parts[0] {
        case "list":
            if let list = store.allLists(includeArchived: true, includeWaitingMeetings: true).first(where: { $0.displayTitle == name }) {
                workbench.go(.list(list.id))
            }
        case "task":
            let kind = BlockKind.task.rawValue
            let tasks = (try? store.context.fetch(FetchDescriptor<Block>(
                predicate: #Predicate { $0.kindRaw == kind && $0.text == name }))) ?? []
            if let task = tasks.first(where: { $0.trashID == nil }), let list = store.list(id: task.listID) {
                workbench.go(.list(list.id))
                navigator.openTask(task.id)
            }
        case "search":
            navigator.isSearchOpen = true
            // After the card has opened, which empties the field.
            Self.later(1) { [workbench] in workbench.searchQuery = name }
        case "actions":
            // ⌘K with nothing typed: the task's actions, the places and the commands.
            navigator.isSearchOpen = true
        case "new-task":
            workbench.go(.today)
            // Once the page is up, so the row opens where it's drawn.
            Self.later(1.2) { [workbench] in workbench.newTask(text: name) }
        case "quick-add":
            // Once the window is up, so the card opens in front of it.
            Self.later(1.5) { QuickCapturePanel.shared.show() }
        case "agent-review":
            // Today with an agent's changes to review, as MacAgentReview: three
            // tasks added and one moved, two minutes ago.
            workbench.go(.today)
            Self.later(1) { [store, mcp] in
                guard let list = store.allLists(includeArchived: false).first(where: { !$0.isSystemInbox }) else { return }
                let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
                let at = Date.now.addingTimeInterval(-120)
                for (title, offset) in [("Draft the workshop proposal outline", 0), ("Pick two test groups", 9),
                                        ("Book a room for the spring kickoff", 6)] {
                    let task = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: list.id))
                    store.setDueDate(calendar.date(byAdding: .day, value: offset, to: today), includesTime: false, for: task)
                    mcp.agentChanges.record(.added, taskID: task.id, title: title, agent: "Claude", before: nil,
                                            after: AgentTaskState(task), at: at)
                }
                let kind = BlockKind.task.rawValue, moved = "Renew passports"
                if let task = (try? store.context.fetch(FetchDescriptor<Block>(
                    predicate: #Predicate { $0.kindRaw == kind && $0.text == moved })))?.first(where: { $0.trashID == nil }) {
                    store.setDueDate(today, includesTime: false, for: task)
                    let before = AgentTaskState(task)
                    store.setDueDate(calendar.date(byAdding: .day, value: 3, to: today), includesTime: false, for: task)
                    mcp.agentChanges.record(.moved, taskID: task.id, title: moved, agent: "Claude", before: before,
                                            after: AgentTaskState(task), at: at)
                }
                store.save()
            }
        default:
            break
        }
    }

    private static func later(_ seconds: Double, _ body: @escaping @MainActor () async -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            await body()
        }
    }
    #endif

    /// Refreshes the widgets when something they mirror changes without a
    /// save: the appearance, the first weekday their weeks start on,
    /// and the calendars, whose revision moves when EventKit reports a change
    /// or the coordinator's own look finds one, so a meeting added, moved or
    /// renamed earlier in the week is read again. Runs from init, then again
    /// after each change it sees.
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

    /// Wires notification handling once the environment is fully built.
    private func installNotificationDelegate() {
        notificationDelegate.onCalendarAction = { [weak calendarNotifications] action, identifier, taskID, occurrenceID in
            calendarNotifications?.handle(action: action, identifier: identifier, taskID: taskID, occurrenceID: occurrenceID)
        }
        chatGPT.wireNotices(delegate: notificationDelegate, inspectedTask: { [weak self] in
            self?.workbench.inspectedTaskID
        }) { [weak self] taskID in
            guard let self else { return }
            bootstrap()
            chatGPT.revealTaskID = taskID
            openMainWindow()
            workbench.go(.handoffs)
            NSApp.activate()
        }
        notificationDelegate.onProjectResponse = { [weak self] id, grouped in
            guard let self else { return }
            bootstrap()
            guard let task = handoffs.taskForNews(id) else { return }
            openMainWindow()
            if grouped { workbench.go(.handoffs) }
            else { workbench.openHandoffTask(task) }
            NSApp.activate()
        }
        notificationDelegate.onTaskResponse = { [weak self] response in self?.handleTaskNotification(response) }
        NotificationService.shared.install(delegate: notificationDelegate)
    }

    /// A task notification's click or button (MacNotify): Done and the
    /// Later menu's snoozes act from the notification (`Workbench.act`),
    /// leaving Openlist where it is, and do nothing to a task that's done,
    /// gone or on its next occurrence since. Only a click, which opens the
    /// task, and Pick a day…, which opens the window's date panel on it,
    /// bring the window forward.
    func handleTaskNotification(_ response: TaskNotificationResponse) {
        bootstrap()
        workbench.act(on: response)
        guard let destination = Self.destination(of: response) else { return }
        reminderNavigation.receive(response.taskID, then: destination == .pickDay ? { [workbench] id in
            guard let task = workbench.store.block(id: id), Workbench.isSchedulable(task) else { return }
            workbench.focusID = id
            workbench.openDatePanel([id], anchor: NXDatePanelAnchor.row(id))
        } : nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Where a task notification's response takes the window, if anywhere:
    /// a click opens the task and Pick a day… its date panel; Done and the
    /// snoozes, acted on or left alone, stay out of the way.
    enum NotificationDestination: Equatable { case task, pickDay }

    static func destination(of response: TaskNotificationResponse) -> NotificationDestination? {
        switch response.kind {
        case .open: .task
        case .action(.pickDay): .pickDay
        case .action: nil
        }
    }

    func send(_ command: EditorCommand) {
        pendingCommand = command
        commandToken &+= 1
    }

    /// File ▸ New Task… (⌘N). The capture lives on the workbench, so a main
    /// window opened for it shows the capture as soon as it appears. On Today
    /// the task it makes is due today, as `openCapture` decides.
    func presentTaskCapture() {
        workbench.newTask()
    }

    /// File ▸ New Tasks by Voice… (⌥⌘R): the voice card and pill over the
    /// window, listening for tasks to file on the page on show, or where
    /// `destination` says (the new-task row's Say it instead), which Apple
    /// Intelligence reads into separate tasks where it can; again while
    /// listening, stops.
    func presentVoiceCapture(for destination: NXVoiceDraft.Destination? = nil) {
        VoicePanel.shared.startInWindow(destination: destination)
    }

    /// Opens an Openlist link, whether a widget sent it or someone put it in
    /// their own text, such as a task note. Returns true for a widget or
    /// Settings link. A widget's link goes where the widget would take you, and
    /// brings Openlist forward as it needs. Anything else, including a widget
    /// link this build cannot open, is read as an item link, whose notice says
    /// what is wrong with it: a link that silently does nothing explains nothing.
    @discardableResult
    func openLink(_ url: URL) -> Bool {
        if LocalLink.opensAgentSettings(url) {
            handoffs.openSettings()
            NSApp.activate(ignoringOtherApps: true)
            return true
        }
        if widgetLinks.receive(url) { return true }
        localLinks.receive(url)
        return false
    }

    func consumeCommand() -> EditorCommand? {
        defer { pendingCommand = nil }
        return pendingCommand
    }

    /// Process-wide setup, including menu-bar-only launches. Samples are limited
    /// to isolated review fixtures so another Mac cannot duplicate demo content.
    func bootstrap() {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        store.bootstrap()
        if sync.state.isEnabled {
            store.prepareForSync()
        } else if libraryMaintenance?.isLocalRestore != true,
                  ReviewSession.identifier != nil, !settings.hasSeededSampleData,
                  store.allLists(includeArchived: true, includeWaitingMeetings: true).allSatisfy(\.isSystemInbox),
                  (try? store.context.fetchCount(FetchDescriptor<Block>())) == 0 {
            settings.firstWeekday = SampleData.firstWeekday
            SampleData.seed(into: store)
            if store.persistenceError == nil { settings.hasSeededSampleData = true }
        }
        store.refreshAllReminders()
        if syncConflicts.isWatching { syncConflicts.readHistory(store.context.container) }
        // Review fixtures never reach the Mac's own Spotlight.
        if ReviewSession.identifier == nil { spotlight.start() }
        navigator.inboxListID = store.inboxList()?.id
        // Where this Mac left the window, as far as the library still has
        // it, before the links that launched the app go on from there, so
        // Back returns to it.
        let place = Self.restoresPlace
            ? navigator.launchPlace(list: { store.list(id: $0)?.id }, label: { store.label(id: $0)?.id },
                                    isTask: { store.block(id: $0)?.isTask == true })
            : (route: AppRoute.today, taskID: nil)
        navigator.replace(with: place.route)
        if let taskID = place.taskID { navigator.openTask(taskID) }
        #if DEBUG
        openLaunchRoute()
        NotificationService.shared.postReviewNotification(from: store)
        #endif
        reminderNavigation.storeReady { [weak store] id in
            guard let store, let task = store.block(id: id), task.isTask,
                  let list = store.list(id: task.listID) else { throw ContentReveal.Unavailable.deleted }
            return try ContentReveal.resolve(.block(id), blocks: store.blocks(inList: list.id), lists: store.allLists(includeArchived: true, includeWaitingMeetings: true))
        }
        sync.checkAccount()
        if sync.state.isEnabled { NSApplication.shared.registerForRemoteNotifications() }
        calendar.bootstrap()
        // Focus as it was when Openlist last quit, paused in the menu bar,
        // once the calendar knows the work it was on; its clock shows there
        // beside the Today ring whether or not the window opens (`NXMenuBarItem`).
        workbench.restoreFocus(from: workbench.savedFocus)
        // After the calendar, so the first snapshot has the day's plan and the
        // work the last run left paused.
        widgetPublisher.refreshNow()
        // Registered after the calendar's own observer, which pauses running
        // work as the app quits, so the widgets are left showing that pause.
        // The publisher writes running work as paused if it gets there first.
        terminationObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
            object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    #if canImport(OpenlistMCP)
                    self?.dotHandoffs.stopDelivery()
                    #endif
                    self?.chatGPT.checkpoint()
                    self?.widgetPublisher.prepareForTermination()
                    // Quitting ends any listening.
                    SayTasksState.set(listening: false)
                }
            }
        calendarNotifications.update()
        store.connectHandoffs(chatGPT,
                              permits: { [weak handoffs] in handoffs?.allowsDraft($0) != false },
                              automatic: { [weak handoffs] in handoffs?.checksProject($0) != true })
        #if canImport(OpenlistMCP)
        if store.persistenceError == nil { dotHandoffs.attach() }
        #endif
        mcp.start(storageAvailable: store.persistenceError == nil)
        if let library = libraryMaintenance,
           library.storage.needsDerivedReset(library.startup, defaults: ReviewSession.defaults) {
            derivedRecoveryTask = Task { [weak self] in
                let recovery = NotificationService.shared.reminders
                await recovery.waitUntilIdle()
                guard let self, !Task.isCancelled else { return }
                library.storage.finishDerivedReset(library.startup, defaults: ReviewSession.defaults,
                    succeeded: store.persistenceError == nil && recovery.libraryReadError == nil
                        && recovery.recoveryError == nil)
            }
        }
        localLinks.storeReady { [weak store] target in
            guard let store else { throw LocalLinkError.targetUnavailable }
            return try LocalLinkNavigation.resolve(target,
                blocks: store.context.fetch(FetchDescriptor<Block>()),
                lists: store.context.fetch(FetchDescriptor<TaskList>()))
        }
        widgetLinks.storeReady()
        TaskIntentHost.listsChanged()
        // Taps the extension queued while the app was not running, an
        // earlier build's queue included.
        WidgetCommandProcessor.adoptEarlierQueue()
        widgetCommands.listenForSignals()
        widgetCommands.drainQueue()
        handoffs.activate()
    }

    /// Reads again what another device's changes reach. This app's own saves
    /// did that as they were made, so with no news only the window is
    /// checked: an own save can take away what it's on.
    private func refreshAfterRemoteChange(hasNews: Bool) {
        guard hasBootstrapped else { return }
        if hasNews {
            store.context.processPendingChanges()
            store.prepareForSync()
            // Imports don't emit local capture events. Retire work for
            // changed tasks without classifying the incoming titles.
            if chatGPT.hasWork { chatGPT.reconcileWorkspace?() }
            // A synced Inbox from another Mac can win the merge and take over.
            navigator.inboxListID = store.inboxList()?.id
            // Its save has just refreshed these, unless it failed.
            if store.awaitsRefresh {
                store.refreshAllReminders()
                calendar.storeDidChange()
                handoffs.libraryChanged()
                NXMenuBarItem.shared.storeDidChange()
            }
            widgetPublisher.refreshNow()
        }
        if let taskID = navigator.openTaskID, store.block(id: taskID) == nil {
            navigator.closeTask()
        }
        if case let .list(id) = navigator.route {
            if let list = store.list(id: id) {
                if list.id != id { navigator.replace(with: .list(list.id)) }
            } else {
                navigator.replace(with: .today)
            }
        }
        // A label the first import took away, one the window reopened on included.
        if case let .label(id) = navigator.route, store.label(id: id) == nil {
            navigator.replace(with: .today)
        }
    }
}

// MARK: - Convenience

extension AppEnvironment {
    /// Every Copy Link, from a menu or Task ▸: the link on the clipboard and
    /// "Link copied" in the tray, or, drawn red as other failed actions are,
    /// the action notice saying why there is none. The link notice is for a
    /// link that can't open.
    func copyLink(to target: LocalLink.Target) {
        do {
            let url = try localLinks.link(to: target)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([url as NSURL])
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
            workbench.showTray("Link copied", icon: "link")
        } catch {
            // In the link notice's words: the library's identity, or the item gone.
            let reason: LocalLinkError = error as? LocalLinkError == .identityUnavailable ? .identityUnavailable : .targetUnavailable
            store.actionError = "The link was not copied. \(reason.localizedDescription)"
        }
    }

    /// Deletes a list, asking first.
    func requestDeleteList(_ list: TaskList) {
        guard !list.isSystemInbox else { return }
        listPendingDeletion = list
    }

    /// Moves the list to Trash as one change with Undo in the tray, stepping
    /// off it if it is the one on screen.
    func performDeleteList(_ list: TaskList) {
        listPendingDeletion = nil
        workbench.trashList(list)
    }
}
