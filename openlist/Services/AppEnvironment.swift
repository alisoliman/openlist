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
        sync.onExported = { [weak conflicts] in conflicts?.exported(startedAt: $0, container: container) }
        sync.onImported = { [weak conflicts] in
            guard let conflicts, conflicts.isWatching else { return }
            conflicts.readHistory(container)
        }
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
        sync.onRemoteChange = { [weak self] in self?.refreshAfterRemoteChange() }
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
    /// (Tools/capture-screens.sh). A screen ("inbox", "today", "calendar" or
    /// "calendar:plan" to open the planner in a narrow window,
    /// "lists", "week", "month", "someday", "done", "activity", "trash", "settings"), "list:<title>",
    /// "task:<title>" (its list with the task's details), "card:<title>" (its
    /// list with the task open into its card), "nested:<title>" (with a list
    /// and an archived list made inside it), "search:<query>",
    /// "actions" (⌘K with nothing typed), "new-task:[<row title>|]<typed>" (Today's
    /// new-task row under that row, or at the top, with the words typed into
    /// it; "↵" or "⇧↵" at the end adds), "quick-add" ("quick-add:<text>" typed), "today-schedule"
    /// (Today with its schedule shown),
    /// "details" (MacTask's list, its task open in the details card;
    /// "details:closed" without it),
    /// "date:<title>" (Today, with the date panel open on that task's row,
    /// "date:<title>|<typed>" with that typed into it) or
    /// "move:<title>|<typed>" (moved there, the toast up),
    /// "voice[:fn|shortcut|window|review|added|denied|settings]" (MacVoice),
    /// "all-done[:last|hide-done|flagged]" (Today with its tasks done, or all
    /// but the last, or with Show Done Today off or only the flagged),
    /// "empty-list[:<name>]" (a list just made, empty), "conflict" (Today
    /// offering MacStates' sync conflict), "focus:<title>[|<m:ss>]" (Focus on
    /// the task), "menubar[:focus]" (the menu bar's panel open),
    /// "calendar-free" (the Calendar with no work under way), "agent-review[:expanded]"
    /// (an agent's changes on Today), "steps:<title>" and "new-list:<name>"
    /// (suggested steps), or "meeting[:inbox]", "meeting-recording",
    /// "meeting-summarising" and "meeting-denied" (a meeting's notes and the
    /// recording indicator).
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
        if let route = screens[parts[0]] { return workbench.go(route) }
        switch parts[0] {
        case "details":
            ReviewTaskDetails.open(name, env: self)
        case "list":
            if let list = store.allLists(includeArchived: true, includeWaitingMeetings: true).first(where: { $0.displayTitle == name }) {
                workbench.go(.list(list.id))
            }
        case "nested":
            // A list with a list inside it and an archived one, as MacList
            // ends: "nested:<title>". Made for the photograph, in the review copy.
            guard let parent = store.allLists().first(where: { $0.displayTitle == name }) else { break }
            let notes = store.createList(title: "Trip notes", icon: "📝", accent: parent.accent)
            notes.parentListID = parent.id
            for title in ["Temples worth the queue", "Where the good matcha is", "Train times"] {
                _ = store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: notes.id))
            }
            let archived = store.createList(title: "Osaka day trip", icon: "🏯", accent: parent.accent)
            archived.parentListID = parent.id
            for title in ["Book the Shinkansen", "Dotonbori at night", "Kuromon market", "Osaka castle"] {
                store.complete(store.appendBlock(kind: .task, text: title, to: DocumentContext(listID: archived.id)), now: .now)
            }
            archived.isArchived = true
            store.save()
            workbench.go(.list(parent.id))
        case "card":
            // The task's list, with the task open into its card (MacList).
            let kind = BlockKind.task.rawValue
            let tasks = (try? store.context.fetch(FetchDescriptor<Block>(
                predicate: #Predicate { $0.kindRaw == kind && $0.text == name }))) ?? []
            if let task = tasks.first(where: { $0.trashID == nil }), let list = store.list(id: task.listID) {
                workbench.go(.list(list.id))
                let id = task.id
                Self.later(1) { [workbench] in
                    workbench.focusID = id
                    workbench.expandedTaskID = id
                }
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
            Self.later(1.2) { [self] in await ReviewScript.newTask(name, env: self) }
        case "quick-add":
            // Once the window is up, so the card opens in front of it;
            // "quick-add:<text>" types that into it.
            Self.later(1.5) { QuickCapturePanel.shared.show() }
            if !name.isEmpty { Self.later(2) { QuickCapturePanel.shared.reviewType(name) } }
        case "voice":
            // MacVoice's card and pill, from a fixture: "voice" or
            // "voice:fn" as held fn, "voice:shortcut", "voice:window" (⌥⌘R,
            // over the window), "voice:review" (stopped, waiting for ↵),
            // "voice:added" (the toast), "voice:denied", or "voice:settings"
            // for Hold fn to talk in Settings.
            reviewVoice(name)
        case "today-schedule":
            workbench.go(.today)
            workbench.showsTodaySchedule = true
        case "conflict":
            // "Changed on two devices" on Today, as MacStates draws it.
            syncConflicts.addReviewConflict(store: store)
            workbench.go(.today)
            // As though Today had just been shown, once the window is up.
            Self.later(1.5) { [syncConflicts] in syncConflicts.offered = syncConflicts.conflicts.last?.id }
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
        case "steps":
            // A task's details with steps suggested for it, as PhoneDraft on the
            // Mac, from a stand-in for the model.
            workbench.stepOffer.assumesAvailable = true
            workbench.stepOffer.suggest = { _, _ in
                try? await Task.sleep(for: .milliseconds(600))
                return ["Pull last quarter's numbers", "Outline the three objectives", "Draft the slides",
                        "Ask Priya for a read", "Rehearse the update"]
            }
            let kind = BlockKind.task.rawValue
            let tasks = (try? store.context.fetch(FetchDescriptor<Block>(
                predicate: #Predicate { $0.kindRaw == kind && $0.text == name }))) ?? []
            if let task = tasks.first(where: { $0.trashID == nil }), let list = store.list(id: task.listID) {
                workbench.go(.list(list.id))
                navigator.openTask(task.id)
            }
        case "meeting":
            // A meeting's notes waiting in the Inbox, as MacMeeting: the
            // artboard's Product guild sync, 32 minutes, recorded here.
            let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
            func day(_ offset: Int) -> Date? { calendar.date(byAdding: .day, value: offset, to: today) }
            let notes = MeetingNotes(
                title: "Product guild sync",
                summary: "The group agreed to try the spring design workshop with two groups in March. Reviews move to every other Tuesday. Sam will draft the proposal before the holidays.",
                actionItems: [.init(title: "Draft the workshop proposal", day: day(6)), .init(title: "Pick two test groups", day: day(9)),
                              .init(title: "Move reviews to alternate Tuesdays", day: nil)],
                transcript: "Let's start with the workshop. We agreed it should stay small, five sessions at most. Two groups could try it in March. I'll draft the proposal before the holidays. Reviews have been crowded, so every other Tuesday might work better. Can someone pick the two test groups by Monday the fourteenth?",
                startedAt: Date.now.addingTimeInterval(-40 * 60), duration: 32 * 60, usedIntelligence: true)
            if let list = store.createMeeting(from: notes, deviceID: store.calendarDeviceID,
                                              yourNotes: "Workshop: keep to five sessions. Ask Robin for a read before sending.") {
                // "meeting:inbox" shows the Inbox it waits in instead.
                workbench.go(name == "inbox" ? .inbox : .list(list.id))
            }
        case "meeting-recording":
            workbench.go(.today)
            Self.later(1) { [workbench] in workbench.meeting.review(.recording(since: Date.now.addingTimeInterval(-(12 * 60 + 7)))) }
        case "meeting-summarising":
            workbench.go(.today)
            Self.later(1) { [workbench] in workbench.meeting.review(.summarising) }
        case "meeting-denied":
            // Record Meeting with the microphone off: Openlist can't hear you.
            workbench.go(.today)
            Self.later(1) { [workbench] in workbench.meeting.review(.microphoneOff) }
        case "new-list":
            // A list just made and named, with steps suggested for it from a
            // stand-in for the model, as PhoneDraft on the Mac.
            workbench.stepOffer.assumesAvailable = true
            workbench.stepOffer.suggest = { _, _ in
                try? await Task.sleep(for: .milliseconds(600))
                return ["Book flights", "Book a place to stay in Neubau", "Check passport validity", "Plan day trip to Krems", "Pack"]
            }
            let list = store.createList(title: name.isEmpty ? "Vienna trip" : name, icon: "✈️", accent: .pink)
            workbench.go(.list(list.id))
        case "all-done":
            // Today with everything on it done (PhoneAllDone on the Mac), the
            // work under way stopped; "all-done:last" leaves its last task,
            // "all-done:hide-done" turns View ▸ Show Done Today off and
            // "all-done:flagged" shows only the flagged.
            workbench.go(.today)
            if name == "hide-done" { workbench.todayHidesDone = true }
            if name == "flagged" { workbench.todayFlaggedOnly = true }
            Self.later(0.5) { [store, calendar] in
                calendar.stopWorking()
                calendar.dismissResume()
                let today = TodayTasks(tasks: store.tasksInOutlineOrder(), now: .now)
                let open = today.main + today.tonight
                for task in name == "last" ? open.dropLast() : open[...] { store.complete(task, now: .now) }
                store.save()
            }
        case "empty-list":
            // A list just made with nothing in it (PhoneEmptyList on the Mac):
            // "empty-list:<name>", Garden by default.
            let list = store.createList(title: name.isEmpty ? "Garden" : name, icon: "📋", accent: .green)
            // Made two hours ago, so no steps are on offer for it (PhoneDraft).
            list.createdAt = .now.addingTimeInterval(-7200)
            store.save()
            workbench.go(.list(list.id))
        case "calendar-free":
            // The Calendar with no work under way, so its card offers the free time.
            workbench.go(.calendar)
            Self.later(0.5) { [calendar] in
                calendar.stopWorking()
                calendar.dismissResume()
            }
        case "menubar":
            // MacMenuBar: the panel open under the item; "menubar:focus" with
            // Focus on Draft Q3 OKRs shrunk to the menu bar, its time left
            // beside the ring.
            workbench.go(.today)
            // Quick capture's shortcut on, as the panel's ⌃Space cap says it
            // is; a review session still never takes the real one.
            settings.quickCaptureHotKeyEnabled = true
            if name == "focus" {
                reviewFocus("Draft Q3 OKRs")
                Self.later(5.5) { [workbench] in workbench.shrinkFocus() }
            }
            Self.later(name == "focus" ? 7 : 2.5) { NXMenuBarItem.shared.openPanel() }
        case "focus":
            reviewFocus(name)
        case "date", "move":
            let pieces = name.split(separator: "|", maxSplits: 1).map(String.init)
            let kind = BlockKind.task.rawValue, title = pieces.first ?? ""
            let tasks = (try? store.context.fetch(FetchDescriptor<Block>(
                predicate: #Predicate { $0.kindRaw == kind && $0.text == title }))) ?? []
            guard let task = tasks.first(where: { $0.trashID == nil }) else { break }
            workbench.go(.today)
            let id = task.id, typed = pieces.count > 1 ? pieces[1] : nil
            if parts[0] == "move" {
                Self.later(1) { [workbench] in
                    if let when = typed.flatMap({ DateParser.parseWhen($0) }) { workbench.setWhen([id], to: when) }
                }
            } else {
                Self.later(1) { [workbench] in
                    workbench.focusID = id
                    workbench.openDatePanel([id], anchor: NXDatePanelAnchor.row(id))
                }
                if let typed { Self.later(1.6) { [workbench] in workbench.datePanelSeed = NXDatePanelSeed(text: typed) } }
            }
        default:
            break
        }
    }

    /// Focus on a task, its work recorded to 6 min 18 s into its second
    /// round, or to "<title>|<m:ss>".
    private func reviewFocus(_ name: String) {
        let pieces = name.split(separator: "|", maxSplits: 1).map(String.init)
        let title = pieces.first ?? name
        let clock = pieces.count > 1 ? pieces[1].split(separator: ":").compactMap { Double($0) } : [31, 18]
        let recorded = clock.count == 2 ? clock[0] * 60 + clock[1] : 31 * 60 + 18
        let kind = BlockKind.task.rawValue
        let tasks = (try? store.context.fetch(FetchDescriptor<Block>(
            predicate: #Predicate { $0.kindRaw == kind && $0.text == title }))) ?? []
        guard let task = tasks.first(where: { $0.trashID == nil }) else { return }
        workbench.go(.today)
        let id = task.id
        // Once the sample's work under way has been taken up.
        Self.later(4) { [workbench, calendar, store] in
            workbench.openFocus(on: id)
            // All of that time on the running session: the sample's
            // earlier work on it counts for nothing.
            let now = Date.now
            guard let session = calendar.activeSession, session.taskID == id else { return }
            for earlier in store.workSessions(taskID: id) where earlier.id != session.id && earlier.endedAt != nil {
                earlier.correctedMinutes = 0
            }
            session.startedAt = now.addingTimeInterval(-recorded)
            store.save()
            workbench.syncFocusWithWork(now: now)
        }
    }

    /// The voice card over the review library, saying the artboard's tasks
    /// (`OpenlistVoiceFixture` says others), with a Travel list as MacVoice has.
    private func reviewVoice(_ mode: String) {
        // "voice:settings": Settings › General with Hold fn to talk on.
        if mode == "settings" {
            settings.voiceHoldsFn = true
            FnHoldMonitor.shared.refresh(enabled: true)
            return Self.later(1) { [workbench] in workbench.go(.settings) }
        }
        workbench.go(.today)
        if !store.allLists().contains(where: { $0.displayTitle == "Travel" }) {
            _ = store.createList(title: "Travel", icon: "✈️", accent: .pink, in: store.defaultSection())
            store.save()
        }
        let said = ProcessInfo.processInfo.environment["OpenlistVoiceFixture"]
            ?? "Renew my passport for the Travel list, due Sunday the 28th of February\n"
            + "Call Robin about the boat tomorrow, put it in Home\n~Buy filters for the"
        let source: VoiceListener.Source = switch mode {
        case "denied": .fixtureFailure(.microphoneDenied)
        case "review", "added": .fixture(said.replacingOccurrences(of: "\n~", with: "\n"))
        default: .fixture(said)
        }
        let trigger: NXVoiceDraft.Trigger = switch mode {
        case "shortcut": .key(settings.voiceCaptureShortcut.display)
        case "window": .key("⌥⌘R")
        case "review", "added": .click
        default: .fn
        }
        Self.later(1.5) { [self] in
            if mode == "window" {
                VoicePanel.shared.startInWindow(source: source)
            } else {
                VoicePanel.shared.start(trigger, destination: VoicePanel.anywhere(self), source: source)
            }
            guard let draft = VoicePanel.shared.draft else { return }
            switch mode {
            case "review": Self.later(1) { draft.stop() }
            case "added": Self.later(1) { draft.addAll() }
            default: break
            }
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
    /// and the calendars, whose revision moves on every reload, so a meeting
    /// added, moved or renamed earlier in the week is read again. That is on
    /// an EventKit change and on the coordinator's periodic refresh, whether
    /// or not a meeting changed. Runs from init, then again after each change
    /// it sees.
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
        chatGPT.wireNotices(delegate: notificationDelegate) { [weak self] taskID in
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
    /// their own text, such as a task note, and returns whether it was a
    /// widget's. A widget's link goes where the widget would take you, and
    /// brings Openlist forward as it needs. Anything else, including a widget
    /// link this build cannot open, is read as an item link, whose notice says
    /// what is wrong with it: a link that silently does nothing explains nothing.
    @discardableResult
    func openLink(_ url: URL) -> Bool {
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
        // Keys and pointer moves for recording motion (Services/ReviewScript.swift).
        if ReviewSession.identifier != nil, let script = ProcessInfo.processInfo.environment["OpenlistReviewScript"] {
            ReviewScript.run(script, env: self)
        }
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

    private func refreshAfterRemoteChange() {
        guard hasBootstrapped else { return }
        store.context.processPendingChanges()
        store.prepareForSync()
        // A synced Inbox from another Mac can win the merge and take over.
        navigator.inboxListID = store.inboxList()?.id
        store.refreshAllReminders()
        calendar.storeDidChange()
        handoffs.libraryChanged()
        NXMenuBarItem.shared.storeDidChange()
        // Another device's work on Focus's task, recorded or paused.
        workbench.syncFocusWithWork()
        widgetPublisher.refreshNow()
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
