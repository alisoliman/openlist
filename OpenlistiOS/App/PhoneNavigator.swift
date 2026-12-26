//
//  PhoneNavigator.swift
//  OpenlistiOS
//

import Foundation
import Observation
import SwiftUI

/// Where the phone is: the dock's tab, each tab's navigation stack,
/// Calendar's days or hours, and the sheet and cover on top. Screens move with
/// `open(_:)`, which presents each route the way the design does; links and
/// notifications use `show(_:)`, which lands from wherever the app was.
@Observable
@MainActor
final class PhoneNavigator {
    /// Calendar's next seven days, or a day's hours pinched in from them.
    enum CalendarMode: Hashable { case days, hours }

    @ObservationIgnored private var shortcutEvents: [String] = []

    private func probe(_ what: String) {
        guard ProcessInfo.processInfo.environment["OpenlistProbeCommands"] == "1" else { return }
        let t = Int(ProcessInfo.processInfo.systemUptime * 1000)
        let event = "\(t) \(what) tab=\(tab) lists=\(listsPath.count) fits=\(taskColumnFits)"
        shortcutEvents.append(event)
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = folder.appendingPathComponent("OpenlistCommands-\(ProcessInfo.processInfo.processIdentifier).txt")
        try? (shortcutEvents.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    var tab: PhoneTab = .today { didSet { probe("changed tab") } }
    var todayPath: [PhoneRoute] = []
    var inboxPath: [PhoneRoute] = []
    var upcomingPath: [PhoneRoute] = []
    var listsPath: [PhoneRoute] = [] { didSet { probe("changed list path") } }
    var calendarPath: [PhoneRoute] = []
    /// Calendar's seven days, or a day's hours in their place.
    var calendarMode: CalendarMode = .days
    /// The hours' day; Today always shows today. Nil follows the current day.
    var timelineDay: Date?

    /// Upcoming keeps the horizon and filters in view across tab changes.
    struct Plan: Equatable, Codable {
        var period: PlanningPeriod = .week
        var filters = UpcomingFilters()
    }
    var plan = Plan()
    @ObservationIgnored var planningClock: () -> (Date, Calendar) = { (.now, .current) }

    /// Explicit links from Today and Calendar land on the named period.
    /// Selecting the tab itself leaves the previous view intact.
    func openUpcoming(_ period: PlanningPeriod) {
        plan = Plan(period: period)
        open(.upcoming)
    }

    private var upcomingCapture: CaptureRequest {
        let (now, calendar) = planningClock()
        return CaptureRequest(listID: plan.filters.listID,
                              dueDay: plan.filters.captureDay(period: plan.period, now: now, calendar: calendar),
                              someday: plan.period == .someday ? true : nil, labelID: plan.filters.labelID)
    }

    var sheet: PhoneSheet? {
        didSet {
            if case let .capture(request) = sheet, request.id == captureListenRequestID { return }
            captureListenRequestID = nil
        }
    }
    var captureListenRequestID: UUID?
    /// The date sheet (`PhoneSwipeDate`) over the page, from a row's swipe or
    /// date, the long-press menu's More, or a selection.
    var dateSheet: DateSheetRequest?
    /// Voice (`PhoneVoice`) over everything, from holding the +.
    var voice: CaptureRequest?
    /// "Openlist can't hear you" in Voice's place, with the request Type
    /// instead opens New task for (MacStates' Microphone off).
    var micOff: CaptureRequest?
    /// "Changed on two devices", offered as Today or its task shows: the
    /// conflict's ID (`SyncConflict.ID`).
    var conflict: UUID?
    /// Each conflict offer's number, and the last whose sheet came up: an
    /// offer that never got there is given back (`OfferSyncConflict`).
    @ObservationIgnored var conflictOffer = 0
    @ObservationIgnored var conflictShownOffer = 0
    /// Voice found the microphone turned down as it asked: "Openlist can't
    /// hear you" shows once Voice has gone.
    @ObservationIgnored var micOffAfterVoice: CaptureRequest?

    /// Voice has gone: what it found, if anything, shows in its place.
    func voiceDismissed() {
        guard let request = micOffAfterVoice else { return }
        micOffAfterVoice = nil
        micOff = request
    }
    /// Search over the page on show, pulled down from it (`PhoneSearch`).
    var search: SearchRequest?
    /// A row held down, lifted over the page with its menu (`PhoneLongPress`).
    var lift: PhoneLift?
    /// The task the lifted row's Move to list… is moving, while its list
    /// picker is up.
    var liftMovesTaskID: UUID?
    /// The ▶ Focus zooms from as it opens (`olFocusSource`): Up next's, or
    /// a task's. Nil opens it as a cover does.
    @ObservationIgnored var focusSource: String?
    /// The Settings sheet's own stack: Activity and Trash push inside it.
    var settingsPath: [PhoneRoute] = []
    var cover: PhoneCover? {
        didSet { if cover != oldValue { coverPath = [] } }
    }
    /// The cover's own stack: a task opened from Working pushes inside it, so
    /// Back returns to the timer rather than to the tab underneath.
    var coverPath: [PhoneRoute] = []
    /// What's typed in Capture and not yet added, kept while something else
    /// takes the screen (a link, a notification, Working) so the next Capture
    /// starts from it. Add and a confirmed Discard drop it.
    var captureDraft: CaptureDraft?
    /// Tasks heard and not yet added, kept with the draft while the app runs.
    @ObservationIgnored var capturedSpoken: [SpokenTask] = []
    /// Counts the times everything on show was put away for somewhere else (a
    /// link, a notification, a cover), so a screen's own sheet closes too
    /// rather than staying over a page that changed under it.
    private(set) var arrivals = 0
    /// Find landed on from elsewhere (a label in Settings › Labels, a link,
    /// the iPad's sidebar), each time: a Find page already on its query
    /// starts over from it, rather than keeping what was edited there.
    private(set) var findArrival = FindArrival(query: "", count: 0)

    struct FindArrival: Equatable {
        let query: String
        let count: Int
    }
    /// Each tab's request to scroll its root page to the top, as tapping the
    /// tab on show at its root asks.
    private(set) var scrollsToTop: [PhoneTab: Int] = [:]
    /// A task page closed by moving its task to Trash, until Undo brings the
    /// task back to reopen it, where it was left.
    @ObservationIgnored private var trashedPage: (task: UUID, tab: PhoneTab, path: [PhoneRoute])?
    /// The cards Triage deals while it's up, which its switch changes: the
    /// Inbox's, or the lists' tasks with no date.
    var triageMode: TriageMode = .inbox
    /// The system Inbox. Set once the store is ready
    /// and again after every sync: another device's Inbox can win the merge.
    var inboxListID: UUID?
    /// Whether the window shows the iPad's sidebar (`PadWorkspace`), where
    /// Capture is a popover from the + and Triage the Inbox's page. The
    /// shell keeps it current with `layoutChanged(usesSidebar:)`.
    private(set) var usesSidebar = false
    /// The window's layout has been set once (`layoutChanged`).
    @ObservationIgnored private var isLaidOut = false
    /// Something the navigator doesn't own covers the window (a page's own
    /// sheet, an alert, a menu), so the window's keys stand down. The iPad's
    /// key catcher keeps it (`windowCovered`).
    private(set) var windowIsCovered = false
    /// Whether the iPad's workspace is wide enough to set a task's page in a
    /// column beside the page it was opened from (`PadWorkspace`) rather than
    /// over it, in either orientation. The workspace keeps it current with
    /// `taskColumnChanged(fits:width:)`.
    private(set) var taskColumnFits = false
    /// The task column's width while it fits (`PadTaskColumnMeasure.width(in:)`):
    /// its ideal, or half the detail where that's less, as in portrait.
    private(set) var taskColumnWidth = PadTaskColumnMeasure.ideal

    #if DEBUG
    /// The component gallery, for design review. Also opens at launch with
    /// `OpenlistComponentGallery=1` in a review session's environment.
    var showsComponentGallery = ReviewSession.identifier != nil
        && ProcessInfo.processInfo.environment["OpenlistComponentGallery"] == "1"

    /// Opens the gallery once any sheet has gone.
    func showComponentGallery() {
        let wait = sheet != nil || cover != nil
        dismissModals()
        Task { [weak self] in
            if wait { try? await Task.sleep(for: .milliseconds(450)) }
            self?.showsComponentGallery = true
        }
    }
    #endif

    /// A sheet or cover waiting for the one on show to go first.
    @ObservationIgnored private var pendingModal: Task<Void, Never>?

    /// Returns once the sheet or cover waiting for the one on show to go
    /// has been presented, or straight away when none waits; tests await
    /// this rather than guess how long the wait takes on a loaded runner.
    func waitingModalPresented() async {
        await pendingModal?.value
    }

    func path(for tab: PhoneTab) -> [PhoneRoute] {
        switch tab {
        case .today: todayPath
        case .inbox: inboxPath
        case .upcoming: upcomingPath
        case .lists: listsPath
        case .calendar: calendarPath
        }
    }

    func setPath(_ path: [PhoneRoute], for tab: PhoneTab) {
        probe("write \(tab) \(path.count)")
        switch tab {
        case .today: todayPath = path
        case .inbox: inboxPath = path
        case .upcoming: upcomingPath = path
        case .lists: listsPath = path
        case .calendar: calendarPath = path
        }
    }

    /// `tab`'s root screen.
    func root(of tab: PhoneTab) -> PhoneRoute {
        switch tab {
        case .today: .today
        case .inbox: .inbox
        case .upcoming: .upcoming
        case .lists: .lists
        case .calendar: calendarMode == .hours ? .timeline : .calendar
        }
    }

    /// The current tab's root screen.
    var tabRoot: PhoneRoute { root(of: tab) }

    /// The screen under `route` in the stack it's on: what its back link names.
    func screen(below route: PhoneRoute) -> PhoneRoute {
        if let cover, let index = coverPath.lastIndex(of: route) {
            return index > 0 ? coverPath[index - 1] : coverRoute(cover)
        }
        if case .settings = sheet, let index = settingsPath.lastIndex(of: route) {
            return index > 0 ? settingsPath[index - 1] : .settings
        }
        let path = path(for: tab)
        if let index = path.lastIndex(of: route) { return index > 0 ? path[index - 1] : tabRoot }
        for other in PhoneTab.allCases where other != tab {
            let path = self.path(for: other)
            if let index = path.lastIndex(of: route) {
                return index > 0 ? path[index - 1] : root(of: other)
            }
        }
        return tabRoot
    }

    /// The pushed route on show in the current tab, if any.
    var topRoute: PhoneRoute? { path(for: tab).last }

    /// The screen on show, modals included.
    var visibleRoute: PhoneRoute {
        if let cover { return coverPath.last ?? coverRoute(cover) }
        switch sheet {
        case .settings: return settingsPath.last ?? .settings
        case let .capture(request): return .capture(request)
        case nil: break
        }
        return topRoute ?? tabRoot
    }

    /// Task detail carries its own action dock. A task's History, a page
    /// inside the task, goes without the dock as its task does, so the dock
    /// doesn't come and go between the two. A page's selection puts its
    /// select bar in the dock's place too (`PhoneSelection`), which the
    /// shells read from the selection.
    var showsDock: Bool {
        switch topRoute {
        case .taskDetail, .taskHistory: false
        default: true
        }
    }

    /// Whether the screen on show has its own bar where the dock would be:
    /// Task detail's actions. The tray rises above it.
    var showsScreenBar: Bool {
        if case .taskDetail = topRoute { return true }
        return false
    }

    /// What the dock's + adds for the place on show: a task in the open
    /// list, today's in Today and Calendar (the hours' day there), else the
    /// Inbox's. Beside a task column, the page the task was opened from.
    var captureRequest: CaptureRequest {
        switch mainPath(for: tab).last ?? tabRoot {
        case let .list(id): CaptureRequest(listID: id)
        case .today, .calendar: CaptureRequest(dueToday: true)
        case .timeline: CaptureRequest(dueToday: true, dueDay: timelineDay)
        case .upcoming: upcomingCapture
        default: CaptureRequest()
        }
    }

    // MARK: Moving

    /// A dock tab. Tapping the tab on show goes back to its root, and at its
    /// root to the top of the page, as iOS tab bars do.
    func select(_ tab: PhoneTab) {
        probe("select \(tab)")
        if self.tab == tab {
            if path(for: tab).isEmpty {
                scrollsToTop[tab, default: 0] += 1
            } else {
                setPath([], for: tab)
            }
        } else {
            self.tab = tab
        }
    }

    /// Numbered shortcuts keep each tab's place. Beside an iPad task
    /// column, selecting the page already shown leaves its task open.
    func selectPlace(_ route: PhoneRoute) {
        probe("command \(route.home)")
        if tab == route.home, mainPath(for: tab).isEmpty, showsTaskColumn { return }
        select(route.home)
    }

    /// How many times `tab`'s root page has been asked to scroll to its top.
    func scrollToTopRequests(for tab: PhoneTab) -> Int { scrollsToTop[tab] ?? 0 }

    /// Opens `route` from the screen on show: a push goes on the stack in
    /// front (the Settings sheet's, when it's up), a tab route switches tab.
    func open(_ route: PhoneRoute) {
        switch route.presentation {
        case .tab(.calendar):
            timelineDay = nil
            showCalendarDays()
        case let .tab(tab):
            dismissModals()
            self.tab = tab
            setPath([], for: tab)
        case let .mode(tab):
            dismissModals()
            self.tab = tab
            setPath([], for: tab)
            calendarMode = .hours
        case .push:
            if cover != nil {
                coverPath = Self.pushing(route, onto: coverPath)
            } else if case .settings = sheet {
                settingsPath = Self.pushing(route, onto: settingsPath)
            } else {
                if sheet != nil { sheet = nil }
                setPath(pushedOnTab(route), for: tab)
            }
        case .sheet:
            if route == .settings {
                guard sheet != .settings else { return }
                settingsPath = []
                present(sheet: .settings)
            } else if case let .capture(request) = route, request.listens, case .capture = sheet {
                present(sheet: captureSheet(route))
            } else if case let .capture(request) = route, request.listens, sheet == nil, cover == nil {
                // Saying a task is its own page now (`PhoneVoice`).
                openVoice(request)
            } else {
                present(sheet: captureSheet(route))
            }
        case .fullScreenCover:
            // Triage already up switches to the cards asked for.
            if case let .triage(mode) = route {
                triageMode = mode
                if usesSidebar { return showTriageInDetail(mode) }
            }
            present(cover: route == .working ? .working : .triage)
        case .settingsStack:
            if case .settings = sheet {
                settingsPath = Self.pushing(route, onto: settingsPath)
            } else {
                settingsPath = [route]
                present(sheet: .settings)
            }
        }
    }

    /// `route` pushed on the tab on show. Beside a task column a task's page
    /// takes the column's place, as picking another row in an inspector's
    /// list does (a row beside it, a subtask, a copy); its history pushes
    /// inside the column; anything else goes on the page beside it, which
    /// the column closes for.
    private func pushedOnTab(_ route: PhoneRoute) -> [PhoneRoute] {
        let path = path(for: tab)
        guard taskColumnFits, let start = Self.taskColumnStart(in: path) else { return Self.pushing(route, onto: path) }
        let main = Array(path[..<start])
        switch route {
        case .taskHistory:
            return Self.pushing(route, onto: path)
        case .taskDetail:
            if path.contains(route) { return Self.pushing(route, onto: path) }
            return main + [route]
        default:
            return Self.pushing(route, onto: main)
        }
    }

    /// Triage beside the sidebar: the Inbox's page in the detail column,
    /// lit as the Inbox in the sidebar, rather than a cover over the whole
    /// window; its Close goes back to the Inbox.
    private func showTriageInDetail(_ mode: TriageMode) {
        dismissModals()
        tab = .inbox
        inboxPath = [.triage(mode)]
    }

    /// The window changed between the sidebar and the dock: Triage's cover
    /// becomes the Inbox's page beside the sidebar. Settings is a sheet in
    /// either; one at the bottom of a stack, where an earlier iPad sidebar
    /// kept it, goes back into its sheet with the pages pushed inside it.
    func layoutChanged(usesSidebar: Bool) {
        let changed = isLaidOut && self.usesSidebar != usesSidebar
        isLaidOut = true
        self.usesSidebar = usesSidebar
        // The dock has no key catcher to say the window's free again.
        if !usesSidebar { windowCovered(false) }
        if !usesSidebar { taskColumnFits = false }
        if usesSidebar, cover == .triage, coverPath.isEmpty {
            pendingModal?.cancel()
            pendingModal = nil
            cover = nil
            showTriageInDetail(triageMode)
        }
        for other in [tab] + PhoneTab.allCases.filter({ $0 != tab }) {
            let path = path(for: other)
            guard let index = path.firstIndex(of: .settings) else { continue }
            setPath(Array(path[..<index]), for: other)
            if other == tab, sheet == nil, cover == nil {
                settingsPath = Array(path[(index + 1)...])
                present(sheet: .settings)
            }
        }
        // Capture is a popover beside the sidebar and a sheet without it:
        // the one up closes, then the other opens, as two can't swap in a
        // frame.
        if changed, case let .capture(request) = sheet {
            presentOnceClosed { $0.sheet = .capture(request) }
        }
    }

    /// A day's hours in Calendar's place, on `day` (nil for today).
    func openTimeline(on day: Date?) {
        timelineDay = day
        open(.timeline)
    }

    /// Calendar's seven days; the hours keep their own day.
    func showCalendarDays() {
        dismissModals()
        tab = .calendar
        calendarPath = []
        calendarMode = .days
    }

    func selectedDay(now: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: timelineDay ?? now)
    }

    func selectDay(_ day: Date, now: Date, calendar: Calendar) {
        timelineDay = calendar.isDate(day, inSameDayAs: now) ? nil : calendar.startOfDay(for: day)
    }

    /// Lands on `route` from wherever the app was, as a link or notification
    /// asks: modals close and the screen opens in its home tab, a task on the
    /// page of its list (the Inbox's tab for the Inbox's tasks).
    func show(_ route: PhoneRoute, in listID: UUID? = nil) {
        switch route {
        case .taskDetail:
            dismissModals()
            if let listID, listID == inboxListID {
                tab = .inbox
                inboxPath = [route]
            } else if let listID {
                tab = .lists
                listsPath = [.list(listID), route]
            } else {
                tab = .today
                todayPath = [route]
            }
        case .list:
            dismissModals()
            tab = .lists
            listsPath = [route]
        case .activity, .find:
            dismissModals()
            tab = route.home
            setPath([route], for: tab)
            if case let .find(query) = route { findArrival = FindArrival(query: query, count: findArrival.count + 1) }
        case let .triage(mode):
            triageMode = mode
            if usesSidebar { return showTriageInDetail(mode) }
            // Over the Inbox, which closing it comes back to. Whatever is
            // up closes first, inside present(cover:).
            tab = .inbox
            inboxPath = []
            present(cover: .triage)
        case .working:
            present(cover: .working)
        case .timeline:
            // A link to the timeline lands on today, whichever day was browsed.
            openTimeline(on: nil)
        default:
            open(route)
        }
    }

    /// Goes back one screen in front: the cover's stack, the Settings sheet's,
    /// or the tab's.
    func pop() {
        if cover != nil, !coverPath.isEmpty {
            coverPath.removeLast()
        } else if case .settings = sheet, !settingsPath.isEmpty {
            settingsPath.removeLast()
        } else {
            var path = path(for: tab)
            guard !path.isEmpty else { return }
            path.removeLast()
            setPath(path, for: tab)
        }
    }

    /// Listens for a task (`PhoneVoice`): over Capture when it's up, which
    /// takes it from there, else on its own page, unless something else is
    /// presented.
    func openVoice(_ request: CaptureRequest) {
        if case let .capture(current) = sheet {
            captureListenRequestID = current.id
            return
        }
        guard !presents else { return }
        lift = nil
        search = nil
        // With the microphone off, Voice can't listen: it says so instead.
        if MicrophoneAccess.isOff {
            micOff = request
        } else {
            voice = request
        }
    }

    /// Opens search over the page on show (`PhoneSearch`), unless something
    /// is presented. Beside the iPad's sidebar, which has a Search of its
    /// own, the sidebar's: the Find page, with what's asked for typed in it.
    func openSearch(query: String = "", filter: SearchFilter = .all) {
        guard !presents else { return }
        if usesSidebar { return show(.find(Self.findQuery(query, filter: filter))) }
        lift = nil
        search = SearchRequest(query: query, filter: filter)
    }

    /// Search's words and filter as Find's query: Done is its "done" word;
    /// Find has no Notes, and All and Open are what it finds anyway.
    static func findQuery(_ query: String, filter: SearchFilter) -> String {
        guard filter == .done else { return query }
        return query.isEmpty ? "done" : "\(query) done"
    }

    /// Opens the date sheet on `ids`, unless something is presented.
    func openDateSheet(_ ids: [UUID], fromSelection: Bool = false, picksDeadline: Bool = false) {
        guard !ids.isEmpty, !presents else { return }
        dateSheet = DateSheetRequest(ids: ids, fromSelection: fromSelection, picksDeadline: picksDeadline)
    }

    /// Something is presented: from the root, a sheet, a cover, the date
    /// sheet, Voice or the lifted row's list picker; or a date sheet a page
    /// presents itself. Another can't present over it.
    private var presents: Bool {
        sheet != nil || cover != nil || dateSheet != nil || voice != nil || liftMovesTaskID != nil || hasPageDateSheet
            || micOff != nil || conflict != nil
    }

    /// Nothing is presented, searched or lifted: a sheet of its own, such
    /// as a sync conflict, can be offered without interrupting anything.
    var isQuiet: Bool { !presents && search == nil && lift == nil }

    /// Whether a held row can lift: nothing is presented and Search isn't
    /// up, under any of which the lift, drawn over the window, couldn't be
    /// seen or put down.
    var canLift: Bool { !presents && search == nil }

    /// Date sheets a page presents itself (a task page's, the morning
    /// walk's, Filing's), up now, by their own ids: the trays under them
    /// stay quiet, so a toast raised in one is announced once, by the
    /// sheet's own. A set, so a sheet that appears twice is counted once.
    private(set) var pageDateSheets: Set<UUID> = []

    /// Whether one of those is up.
    var hasPageDateSheet: Bool { !pageDateSheets.isEmpty }

    /// A page's own date sheet came up, or went.
    func pageDateSheet(_ id: UUID, up: Bool) {
        if up { pageDateSheets.insert(id) } else { pageDateSheets.remove(id) }
    }

    /// One of the page's own layers is up (the date sheet, a page's own date
    /// sheet, Voice, Search, a lifted row or its list picker): its keys and
    /// taps come first, so the iPad's keys and shortcuts stand back.
    var layerIsUp: Bool {
        dateSheet != nil || voice != nil || search != nil || lift != nil || liftMovesTaskID != nil || hasPageDateSheet
    }

    /// Something the navigator doesn't own came over the window, or went.
    func windowCovered(_ covered: Bool) {
        if windowIsCovered != covered { windowIsCovered = covered }
    }

    func dismissSheet() { sheet = nil }
    func dismissCover() { cover = nil }

    func dismissModals() {
        pendingModal?.cancel()
        pendingModal = nil
        sheet = nil
        cover = nil
        dateSheet = nil
        lift = nil
        liftMovesTaskID = nil
        search = nil
        voice = nil
        micOff = nil
        conflict = nil
        // Settings' own stack goes with its sheet, so it opens at its root.
        settingsPath = []
        arrivals += 1
    }

    /// `route` on top of `path`; a screen already in it is gone back to
    /// rather than pushed again, so links between pages (a task and its
    /// history, Activity and a task) never pile up a stack to back out of.
    static func pushing(_ route: PhoneRoute, onto path: [PhoneRoute]) -> [PhoneRoute] {
        guard let index = path.lastIndex(of: route) else { return path + [route] }
        return Array(path.prefix(through: index))
    }

    /// The screen a cover shows at its root.
    private func coverRoute(_ cover: PhoneCover) -> PhoneRoute {
        cover == .working ? .working : .triage(triageMode)
    }

    private func captureSheet(_ route: PhoneRoute) -> PhoneSheet {
        if case let .capture(request) = route { return .capture(request) }
        return .capture(CaptureRequest())
    }

    private func present(sheet newSheet: PhoneSheet) {
        if case let .capture(current) = sheet, case let .capture(incoming) = newSheet {
            if incoming.listens { captureListenRequestID = current.id }
            return
        }
        guard sheet != newSheet || pendingModal != nil else { return }
        presentOnceClosed { $0.sheet = newSheet }
    }

    private func present(cover newCover: PhoneCover) {
        guard cover != newCover || pendingModal != nil else {
            // Working asked for while it's up comes back to the timer.
            coverPath = []
            return
        }
        presentOnceClosed { $0.cover = newCover }
    }

    /// Sheets and covers present from the root, which can't present one while
    /// another is up or going: whatever is up goes first, then the next once
    /// it has, however the change came (a tap, a link, a notification).
    private func presentOnceClosed(_ present: @escaping @MainActor (PhoneNavigator) -> Void) {
        pendingModal?.cancel()
        pendingModal = nil
        arrivals += 1
        guard presents else { return present(self) }
        sheet = nil
        cover = nil
        dateSheet = nil
        voice = nil
        micOff = nil
        conflict = nil
        liftMovesTaskID = nil
        pendingModal = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let self else { return }
            pendingModal = nil
            present(self)
        }
    }

    // MARK: The iPad's task column

    /// Where `path` divides for the task column: the first task page with
    /// only task pages above it (its history, a subtask's page), or nil when
    /// no task page is on top.
    static func taskColumnStart(in path: [PhoneRoute]) -> Int? {
        var start: Int?
        for index in path.indices.reversed() {
            switch path[index] {
            case .taskDetail: start = index
            case .taskHistory: continue
            default: return start
            }
        }
        return start
    }

    /// The task pages `tab`'s column shows, while the window sets them beside
    /// the page they were opened from; else none.
    func taskColumn(for tab: PhoneTab) -> [PhoneRoute] {
        let path = path(for: tab)
        guard taskColumnFits, let start = Self.taskColumnStart(in: path) else { return [] }
        return Array(path[start...])
    }

    /// `tab`'s stack less its task column: what the tab's navigation stack
    /// shows. The whole stack where there's no column.
    func mainPath(for tab: PhoneTab) -> [PhoneRoute] {
        let path = path(for: tab)
        guard taskColumnFits, let start = Self.taskColumnStart(in: path) else { return path }
        return Array(path[..<start])
    }

    /// The tab's navigation stack moved (a swipe back): a column open beside
    /// the page that went goes with it.
    func setMainPath(_ main: [PhoneRoute], for tab: PhoneTab) {
        probe("navigation binding \(tab) \(main.count)")
        guard main != mainPath(for: tab) else { return }
        setPath(main, for: tab)
    }

    /// Whether the tab on show has a task open in a column of its own.
    var showsTaskColumn: Bool { !taskColumn(for: tab).isEmpty }

    /// Closes the task column on the tab on show, leaving the page beside it.
    func closeTaskColumn() {
        let main = mainPath(for: tab)
        if main != path(for: tab) { setPath(main, for: tab) }
    }

    /// The workspace's width changed whether a task column fits beside a
    /// page, or how wide it is, or the workspace went (the window narrowed
    /// to the dock).
    func taskColumnChanged(fits: Bool, width: CGFloat = PadTaskColumnMeasure.ideal) {
        if taskColumnFits != fits { probe("column change \(fits)") }
        if taskColumnFits != fits { taskColumnFits = fits }
        if taskColumnWidth != width { taskColumnWidth = width }
    }

    // MARK: Trash from a task's page

    /// The task's page, on show, closes as its task goes to Trash; Undo, from
    /// where it was left, opens it again.
    func closeTrashedPage(of taskID: UUID) {
        guard topRoute == .taskDetail(taskID) || coverPath.last == .taskDetail(taskID)
            || (sheet == .settings && settingsPath.last == .taskDetail(taskID)) else { return }
        pop()
        trashedPage = cover == nil && sheet == nil ? (taskID, tab, path(for: tab)) : nil
    }

    /// After an Undo: the page closed for its task's trashing comes back if
    /// the task did and nothing else moved since.
    func reopenTrashedPage(taskExists: (UUID) -> Bool) {
        guard let page = trashedPage else { return }
        trashedPage = nil
        guard taskExists(page.task), cover == nil, sheet == nil, tab == page.tab, path(for: tab) == page.path else { return }
        setPath(page.path + [.taskDetail(page.task)], for: tab)
    }

    // MARK: Restoring

    /// Where the phone is, as its scene keeps it to come back to after the
    /// system has ended the app in the background: the tab and each tab's
    /// stack, Today's view, and Settings, Capture or a cover with what they
    /// showed. Quitting the app clears it, as the system clears a scene's
    /// storage then.
    struct Place: Codable, Equatable {
        var tab: PhoneTab = .today
        var today: [PhoneRoute] = []
        var inbox: [PhoneRoute] = []
        var upcoming: [PhoneRoute] = []
        var lists: [PhoneRoute] = []
        var calendar: [PhoneRoute] = []
        /// Calendar shows a day's hours.
        var showsTimeline = false
        var timelineDay: Date?
        var plan = Plan()
        var sheet: PhoneSheet?
        var settingsPath: [PhoneRoute] = []
        var cover: PhoneCover?
        var coverPath: [PhoneRoute] = []
        var triageMode: TriageMode = .inbox
        var captureDraft: CaptureDraft?
    }

    var place: Place {
        Place(tab: tab, today: todayPath, inbox: inboxPath, upcoming: upcomingPath, lists: listsPath, calendar: calendarPath,
              showsTimeline: calendarMode == .hours, timelineDay: timelineDay, plan: plan, sheet: sheet,
              settingsPath: sheet == .settings ? settingsPath : [], cover: cover, coverPath: cover == nil ? [] : coverPath,
              triageMode: triageMode, captureDraft: captureDraft)
    }

    /// Whether nothing has moved the phone since launch: Today, Calendar's
    /// days, every stack at its root and nothing on top. A place is only put back here,
    /// never over where a launch route or a link already went.
    var isAtLaunch: Bool {
        tab == .today && calendarMode == .days && sheet == nil && cover == nil
            && PhoneTab.allCases.allSatisfy { path(for: $0).isEmpty }
    }

    /// Puts the phone back at `place`, keeping only what can still be shown:
    /// each stack keeps the screens pushed there (and Settings' its own), a
    /// browsed day that's past goes back to today, Working only comes back
    /// while there is work, and Capture never starts listening by itself.
    /// The caller repairs the stacks against the library afterwards.
    func restore(_ place: Place, today: Date, hasWork: Bool) {
        // Settings at the bottom of a stack, where an earlier iPad sidebar
        // put it, stays there with the pages inside it; `layoutChanged`
        // moves them to the sheet as the window appears.
        func pushed(_ path: [PhoneRoute]) -> [PhoneRoute] {
            guard path.first == .settings else { return path.filter { $0.presentation == .push } }
            return [.settings]
                + path.dropFirst().filter { $0.presentation == .push || $0.presentation == .settingsStack }
        }
        tab = place.tab
        inboxPath = pushed(place.inbox)
        upcomingPath = pushed(place.upcoming)

        // The three-tab version could push the Inbox above a list or
        // Today. Restore what was open on each side of that boundary.
        func migrated(_ path: [PhoneRoute], from source: PhoneTab) -> [PhoneRoute] {
            guard let at = path.lastIndex(of: .inbox) else { return pushed(path) }
            if place.tab == source || inboxPath.isEmpty {
                inboxPath = pushed(Array(path.suffix(from: path.index(after: at))))
            }
            if place.tab == source { tab = .inbox }
            return pushed(Array(path[..<at]))
        }
        todayPath = migrated(place.today, from: .today)
        listsPath = migrated(place.lists, from: .lists)
        calendarPath = migrated(place.calendar, from: .calendar)
        calendarMode = place.showsTimeline ? .hours : .days
        timelineDay = place.timelineDay.flatMap { $0 >= today ? $0 : nil }
        plan = place.plan
        triageMode = place.triageMode
        captureDraft = place.captureDraft
        switch place.sheet {
        case .settings:
            settingsPath = place.settingsPath.filter { $0.presentation == .push || $0.presentation == .settingsStack }
            sheet = .settings
        case let .capture(request):
            var request = request
            request.listens = false
            sheet = .capture(request)
        case nil:
            if let cover = place.cover, cover != .working || hasWork {
                self.cover = cover
                coverPath = pushed(place.coverPath)
            }
        }
    }

    // MARK: After a sync

    /// Keeps every stack on screens that still exist once another device's
    /// changes arrive: a merged list's page follows the list it merged into,
    /// and a deleted, trashed or unavailable task or list leaves its stack
    /// with whatever was pushed above it.
    func repair(list resolveList: (UUID) -> UUID?, taskExists: (UUID) -> Bool) {
        func repaired(_ path: [PhoneRoute]) -> [PhoneRoute] {
            var result: [PhoneRoute] = []
            for route in path {
                switch route {
                case let .list(id):
                    guard let resolved = resolveList(id) else { return result }
                    result.append(.list(resolved))
                case let .taskDetail(id):
                    guard taskExists(id) else { return result }
                    result.append(route)
                default:
                    result.append(route)
                }
            }
            return result
        }
        for tab in PhoneTab.allCases {
            let path = path(for: tab)
            let fixed = repaired(path)
            if fixed != path { setPath(fixed, for: tab) }
        }
        let settings = repaired(settingsPath)
        if settings != settingsPath { settingsPath = settings }
        let covered = repaired(coverPath)
        if covered != coverPath { coverPath = covered }
        if case let .capture(request) = sheet, let listID = request.listID, resolveList(listID) == nil {
            // The sheet keeps what's typed; the list it started on is gone.
            var fixed = request
            fixed.listID = nil
            sheet = .capture(fixed)
        }
    }
}

extension PhoneNavigator.Place {
    /// Read old Work stacks as Today. Other saved destinations use
    /// their original keys, including versions with an Inbox tab.
    private enum LegacyKeys: String, CodingKey { case work, tab }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        func stack<Key: CodingKey>(_ key: Key, in container: KeyedDecodingContainer<Key>) -> [PhoneRoute] {
            (try? container.decodeIfPresent([LenientRoute].self, forKey: key))?.compactMap(\.route) ?? []
        }
        let oldTab = try? legacy.decodeIfPresent(String.self, forKey: .tab)
        tab = (try? container.decodeIfPresent(PhoneTab.self, forKey: .tab)) ?? .today
        today = stack(.today, in: container)
        lists = stack(.lists, in: container)
        calendar = stack(.calendar, in: container)
        inbox = stack(.inbox, in: container).filter { $0 != .inbox }
        upcoming = stack(.upcoming, in: container)
        plan = (try? container.decodeIfPresent(PhoneNavigator.Plan.self, forKey: .plan)) ?? .init()
        // Work's tab: Today, with what was pushed there still on show, and
        // not an older Today stack when Work was at its root.
        let work = stack(.work, in: legacy)
        showsTimeline = (try? container.decodeIfPresent(Bool.self, forKey: .showsTimeline)) ?? false
        // Before Calendar had its own tab, the timeline and pages pushed on
        // it belonged to Today. A four-tab payload always carried these keys;
        // don't move a modern Today stack when Calendar is merely in hours mode.
        if (legacy.contains(.work) || (container.contains(.inbox) && !container.contains(.calendar))), showsTimeline {
            calendar = today
            today = []
            if oldTab == "today" { tab = .calendar }
        }
        if oldTab == "work" { today = work }
        timelineDay = try? container.decodeIfPresent(Date.self, forKey: .timelineDay)
        sheet = try? container.decodeIfPresent(PhoneSheet.self, forKey: .sheet)
        settingsPath = stack(.settingsPath, in: container)
        cover = try? container.decodeIfPresent(PhoneCover.self, forKey: .cover)
        coverPath = stack(.coverPath, in: container)
        triageMode = (try? container.decodeIfPresent(TriageMode.self, forKey: .triageMode)) ?? .inbox
        captureDraft = try? container.decodeIfPresent(CaptureDraft.self, forKey: .captureDraft)
    }

    /// A saved route, or nil for one this version no longer has.
    private struct LenientRoute: Decodable {
        let route: PhoneRoute?

        init(from decoder: Decoder) throws {
            route = try? decoder.singleValueContainer().decode(PhoneRoute.self)
        }
    }
}

/// What Capture held when it went: the text typed, the list it was going to,
/// a date and deadline picked for it, the words kept as text, and its note.
struct CaptureDraft: Codable, Equatable {
    var text: String
    var listID: UUID?
    var dueDate: CaptureDueDate = .automatic
    /// Optional, so a place saved before notes reads back as it was.
    var note: String?
    /// The deadline picked in the date panel.
    var deadline: Date?
    /// Tokens kept as text ("Keep “tomorrow” as text"); optional, as notes.
    var literals: [String]?
    /// A missing wrapper is from a draft saved before Capture kept its default.
    var defaultDay: DefaultDay?
    /// A label inherited from Upcoming stays with the draft across tabs.
    var labelID: UUID?

    struct DefaultDay: Codable, Equatable {
        let date: Date?
        var someday: Bool?
    }
}

/// The iPad task column's measures (`PadTaskColumn`). They sit with the
/// navigator, which keeps the column's width, so it builds without the
/// views (`Tools/run-voice-checks.sh`).
enum PadTaskColumnMeasure {
    /// The task page's measure: a phone's and a little more, the width it's
    /// composed for.
    static let ideal: CGFloat = 420
    /// The least either side of the hairline keeps: a phone's measure.
    static let least: CGFloat = 390

    /// The column's width in a detail `width` wide, or nil where the page
    /// and the column can't each keep a phone's measure (an iPad mini in
    /// portrait, Split View): its ideal, or half the detail where that's
    /// less, so an 11-inch iPad in portrait (834 pt) holds the two as
    /// halves.
    static func width(in width: CGFloat) -> CGFloat? {
        guard width >= least * 2 + 1 else { return nil }
        return min(ideal, ((width - 1) / 2).rounded(.down))
    }
}
