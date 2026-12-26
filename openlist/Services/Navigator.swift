//
//  Navigator.swift
//  openlist
//

import Foundation
import SwiftUI

/// Everywhere the sidebar can take you.
enum AppRoute: Hashable {
    case inbox
    case today
    case calendar
    case activity
    case handoffs
    case lists
    case thisWeek
    case thisMonth
    case someday
    case done
    case query(String)
    case list(UUID)
    case label(UUID)
    case trash
    case settings

    var listID: UUID? {
        if case let .list(id) = self { return id }
        return nil
    }

    /// How the route is saved for the next launch to open on: nil for
    /// Settings, which a launch never opens on.
    var savedValue: String? {
        switch self {
        case .inbox: "inbox"
        case .today: "today"
        case .calendar: "calendar"
        case .activity: "activity"
        case .lists: "lists"
        case .thisWeek: "week"
        case .thisMonth: "month"
        case .someday: "someday"
        case .done: "done"
        case let .query(text): "query:\(text)"
        case .trash: "trash"
        case .settings, .handoffs: nil
        case let .list(id): "list:\(id.uuidString)"
        case let .label(id): "label:\(id.uuidString)"
        }
    }

    init?(savedValue: String) {
        if savedValue.hasPrefix("query:") {
            let text = String(savedValue.dropFirst("query:".count))
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            self = .query(text)
            return
        }
        let parts = savedValue.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count == 2 ? UUID(uuidString: parts[1]) : nil) {
        case ("inbox", nil): self = .inbox
        case ("today", nil): self = .today
        case ("calendar", nil): self = .calendar
        case ("activity", nil): self = .activity
        case ("lists", nil): self = .lists
        case ("week", nil): self = .thisWeek
        case ("month", nil): self = .thisMonth
        case ("someday", nil): self = .someday
        case ("done", nil): self = .done
        case ("trash", nil): self = .trash
        case let ("list", id?): self = .list(id)
        case let ("label", id?): self = .label(id)
        // The retired Work and Tasks pages among them: a launch opens Today.
        default: return nil
        }
    }
}

/// The places' keys, in one place: the View menu, the key monitor, the
/// palette, ⌘/ and the sidebar's ⌘-held hints all read them here.
extension AppRoute {
    /// Preserve the first four shortcuts when adding Upcoming.
    static let numbered: [AppRoute] = [.today, .calendar, .inbox, .lists, .thisWeek]

    /// The G chords: G then the letter.
    static let goKeys: [(key: Character, route: AppRoute)] = [
        ("t", .today), ("i", .inbox), ("u", .thisWeek), ("c", .calendar), ("l", .lists), ("h", .activity),
    ]

    /// The route's ⌘-number, 1 to 5, or nil.
    var commandNumber: Int? { Self.numbered.firstIndex(of: self).map { $0 + 1 } }

    /// "⌘1", or "".
    var commandKey: String { commandNumber.map { "⌘\($0)" } ?? "" }

    /// The route's G chord's letter, or nil.
    var goKey: Character? { Self.goKeys.first { $0.route == self }?.key }

    /// "⌘1 or G then T", as a place's help names its keys.
    var keysHelp: String {
        [commandKey, goKey.map { "G then \($0.uppercased())" } ?? ""].filter { !$0.isEmpty }.joined(separator: " or ")
    }

    /// The route a G chord's letter goes to.
    static func route(goKey: String) -> AppRoute? {
        goKeys.first { String($0.key) == goKey }?.route
    }
}

/// Drives which view is on screen, plus the back/forward history behind ⌘[ and ⌘].
@Observable
@MainActor
final class Navigator {
    private(set) var route: AppRoute = .today {
        // Settings has no saved value, so a launch opens where Settings was opened from.
        didSet { if route != oldValue, let saved = route.savedValue { defaults?.set(saved, forKey: Self.routeKey) } }
    }

    private var listViewModes: [UUID: ListViewMode] = [:]
    @ObservationIgnored private let defaults: UserDefaults?
    private static let listViewModesKey = "listViewModes"
    private static let routeKey = "route"
    private static let openTaskKey = "openTaskID"

    /// Where this Mac last left the window: the page, and the task the
    /// details showed. Read as the navigator is made, and only read: the
    /// launch opens on them once the library says they're still there
    /// (`launchPlace`), on Today until then.
    let launchRoute: AppRoute?
    let launchTaskID: UUID?

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        launchRoute = defaults?.string(forKey: Self.routeKey).flatMap(AppRoute.init(savedValue:))
        launchTaskID = defaults?.string(forKey: Self.openTaskKey).flatMap(UUID.init(uuidString:))
        for (id, raw) in defaults?.dictionary(forKey: Self.listViewModesKey) ?? [:] {
            if let id = UUID(uuidString: id), let raw = raw as? String,
               let mode = ListViewMode(rawValue: raw) { listViewModes[id] = mode }
        }
    }

    /// The page and task a launch opens on: where this Mac left them, as far
    /// as the library still has them. `list` follows a list merged into
    /// another and says nil for one gone or in Trash; `label` does the same
    /// for a label, and `isTask` says whether the task is still there. A
    /// page that's gone opens Today; a task that's gone, no details.
    func launchPlace(list: (UUID) -> UUID?, label: (UUID) -> UUID?, isTask: (UUID) -> Bool) -> (route: AppRoute, taskID: UUID?) {
        let route: AppRoute = switch launchRoute {
        case let .list(id)?: list(id).map { self.route(showing: $0) } ?? .today
        case let .label(id)?: label(id).map(AppRoute.label) ?? .today
        case let saved?: saved
        case nil: .today
        }
        return (route, launchTaskID.flatMap { isTask($0) ? $0 : nil })
    }

    /// The system Inbox list, so `.inbox` follows that list's presentation.
    /// Set by the app once the store is ready; nil in standalone checks.
    var inboxListID: UUID?

    /// The list a reveal opened as a document for this visit only, the Inbox
    /// among them. Leaving the list or choosing a presentation ends it; it is
    /// never saved.
    private var revealedDocumentListID: UUID?

    /// The Inbox shown as triage for this visit only, as the widget's Triage
    /// link asks, whatever this Mac chose for it. Leaving the Inbox or
    /// choosing a presentation ends it; it is never saved.
    private var isTriageVisit = false

    /// Lists open as their document, and the Inbox as triage, until this Mac
    /// chooses otherwise for them.
    func listViewMode(for listID: UUID) -> ListViewMode {
        if listID == revealedDocumentListID, shows(listID) { return .document }
        if isTriageVisit, listID == inboxListID, route == .inbox { return .tasks }
        return listViewModes[listID] ?? defaultViewMode(for: listID)
    }

    /// Turns the Inbox on show to triage until it is left, even where this Mac
    /// shows it as a document.
    func showInboxTriage() {
        guard route == .inbox, let inboxListID else { return }
        let shown = listViewMode(for: inboxListID)
        isTriageVisit = true
        if revealedDocumentListID == inboxListID { revealedDocumentListID = nil }
        guard shown != .tasks else { return }
        contentReveal = nil
        clearSelection()
    }

    /// Ends a triage visit on show, so the Inbox follows this Mac's choice
    /// again, as the widget's Inbox link asks.
    func followInboxPresentation() {
        guard isTriageVisit, let inboxListID else { return }
        let shown = listViewMode(for: inboxListID)
        isTriageVisit = false
        guard listViewMode(for: inboxListID) != shown else { return }
        contentReveal = nil
        clearSelection()
    }

    private func defaultViewMode(for listID: UUID) -> ListViewMode {
        listID == inboxListID ? .tasks : .document
    }

    func setListViewMode(_ mode: ListViewMode, for listID: UUID) {
        let shown = listViewMode(for: listID)
        if revealedDocumentListID == listID { revealedDocumentListID = nil }
        if listID == inboxListID { isTriageVisit = false }
        if (listViewModes[listID] ?? defaultViewMode(for: listID)) != mode {
            listViewModes[listID] = mode
            defaults?.set(Dictionary(uniqueKeysWithValues: listViewModes.map { ($0.key.uuidString, $0.value.rawValue) }),
                          forKey: Self.listViewModesKey)
        }
        guard shown != mode else { return }
        if shows(listID) {
            contentReveal = nil
            clearSelection()
        }
    }

    /// Whether the page on show is the list's: its own, or the Inbox's.
    func shows(_ listID: UUID) -> Bool {
        route == .list(listID) || (route == .inbox && listID == inboxListID)
    }

    /// Where a list's content is shown: the Inbox's on the Inbox, as
    /// everywhere else in the app, and any other list's on its page.
    func route(showing listID: UUID) -> AppRoute {
        listID == inboxListID ? .inbox : .list(listID)
    }

    /// The list whose document is on show: any list, drawn as the Next list
    /// document in either presentation, or the Inbox shown as a document.
    var documentListID: UUID? {
        switch route {
        case let .list(id): id
        case .inbox: inboxListID.flatMap { listViewMode(for: $0) == .document ? $0 : nil }
        default: nil
        }
    }

    /// Whether the screen on show is a document that takes the outline's menu
    /// commands. Everything else is a Next screen served by the workbench
    /// targets.
    var documentOwnsEditorCommands: Bool { documentListID != nil }

    /// The task the details card shows, if any.
    var openTaskID: UUID? {
        didSet {
            if openTaskID != oldValue {
                stepOrigins = []
                defaults?.set(openTaskID?.uuidString, forKey: Self.openTaskKey)
            }
        }
    }
    /// Only the details pages visited by clicking steps, separate from the sidebar's history.
    var stepOrigins: [UUID] = []

    /// Blocks selected in the current document: the line being written, or
    /// the line a reveal lands on. The document's menu commands act on them.
    var selection: Set<UUID> = []
    private(set) var rowSelection = BlockSelection()

    /// Private drag identity is per environment/library, not a persisted block ID.
    let blockDragSessionID = UUID()

    func reconcileSelection(scope: UUID, visible: [UUID]) {
        selection = rowSelection.reconcile(in: scope, visible: visible, selected: selection)
    }

    func selectForEditing(_ id: UUID, scope: UUID, visible: [UUID]) {
        selection = rowSelection.select(id, in: scope, visible: visible, selected: selection)
    }

    func clearSelection() {
        selection.removeAll()
        rowSelection.clear()
    }

    // Overlays.
    var isSearchOpen = false

    /// Reusable exact-content navigation, retained only while viewing its page.
    private(set) var contentReveal: ContentReveal?
    private(set) var searchActivation = 0

    func reveal(_ request: ContentReveal) {
        // Revealing a target is an editing action, including in the same list.
        clearSelection()
        go(to: route(showing: request.listID))
        // Exact-content navigation must reveal prose and collapsed hierarchy,
        // including when this list was last viewed as a task-only queue. The
        // document is for this visit: the list's saved presentation stays.
        // A task, which opens in its details, and a list itself land on the
        // list as this Mac shows it, as a search hit does; only a line, its
        // note or a list's description needs the document. The Inbox's
        // document draws no description, so only a line opens it. A document
        // this visit already opened stays, as a search hit leaves it; a new
        // route has ended it already.
        let revealsLine = request.blockID != nil && request.taskID == nil
        let revealsSummary = request.listID != inboxListID && request.revealsSummary(for: request.listID)
        if revealsLine || revealsSummary { revealedDocumentListID = request.listID }
        openTaskID = request.taskID
        // Only a line is selected; a task lands on the workbench's focus, as
        // a search hit does, so the targets follow the focus from there.
        selection = revealsLine ? request.blockID.map { [$0] } ?? [] : []
        contentReveal = request
        searchActivation &+= 1
    }

    /// Ends a reveal in place: what it exposed folds back, and the line it
    /// selected lets go, unless the selection has moved on. The document a
    /// reveal opened lasts the visit.
    func finishReveal() {
        if let id = contentReveal?.blockID, selection == [id] { clearSelection() }
        contentReveal = nil
    }

    /// Lets go of the line a reveal selected once the focus moves to a row,
    /// as the design's targets follow the focus. A line being written keeps
    /// its selection, which leaving it clears.
    func releaseRevealSelection() {
        guard rowSelection.scopeID == nil, !selection.isEmpty else { return }
        selection.removeAll()
    }

    /// A page in the history, and where it was scrolled to when it was left.
    private struct Visit {
        var route: AppRoute
        var scrollOffset: CGFloat?
    }

    private var backStack: [Visit] = []
    private var forwardStack: [Visit] = []
    /// Where each route's page is scrolled to, as the page reports it.
    @ObservationIgnored private var scrollOffsets: [AppRoute: CGFloat] = [:]
    /// The route Back or Forward just returned to, until its page has taken
    /// the place it was left at.
    @ObservationIgnored private var returnedRoute: AppRoute?

    /// Read by the checks: the offset `rememberScrollOffset` saved for `route`.
    func scrollOffset(for route: AppRoute) -> CGFloat? { scrollOffsets[route] }

    func rememberScrollOffset(_ offset: CGFloat, for route: AppRoute) {
        guard offset.isFinite else { return }
        // ScrollPosition uses native content coordinates, including the
        // negative offset at the top beneath a macOS toolbar.
        scrollOffsets[route] = offset
    }

    /// Where a page appearing for `route` should scroll to: where it was
    /// left, once, when Back or Forward returned to it. `nil` for a new
    /// visit, which starts at the top.
    func takeScrollRestoration(for route: AppRoute) -> CGFloat? {
        guard returnedRoute == route else { return nil }
        returnedRoute = nil
        return scrollOffsets[route]
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    /// The pages Back and Forward go to, for the controls to name them.
    var backRoute: AppRoute? { backStack.last?.route }
    var forwardRoute: AppRoute? { forwardStack.last?.route }

    /// Navigates, pushing the current route onto the back stack. The open task
    /// stays open, as it does going Back and Forward: the details belong to
    /// the window, not to the screen.
    func go(to newRoute: AppRoute) {
        guard newRoute != route else { return }
        backStack.append(Visit(route: route, scrollOffset: scrollOffsets[route]))
        forwardStack.removeAll()
        route = newRoute
        startVisit(returning: nil)
        revealedDocumentListID = nil
        isTriageVisit = false
        contentReveal = nil
        clearSelection()
        trimHistory()
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(Visit(route: route, scrollOffset: scrollOffsets[route]))
        route = previous.route
        startVisit(returning: previous)
        revealedDocumentListID = nil
        isTriageVisit = false
        contentReveal = nil
        clearSelection()
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(Visit(route: route, scrollOffset: scrollOffsets[route]))
        route = next.route
        startVisit(returning: next)
        revealedDocumentListID = nil
        isTriageVisit = false
        contentReveal = nil
        clearSelection()
    }

    /// Replaces the current route without disturbing history — used when the
    /// list you are viewing is deleted underneath you. The details stay,
    /// as it does going anywhere else: what took its task away closes it.
    func replace(with newRoute: AppRoute) {
        route = newRoute
        startVisit(returning: nil)
        revealedDocumentListID = nil
        isTriageVisit = false
        contentReveal = nil
        clearSelection()
    }

    /// Takes the pages `exists` says are gone out of the history, as after
    /// Delete everything, so Back and Forward never land on one. A visit
    /// left beside another of the same page joins it, and neither side
    /// starts with the page on show.
    func pruneHistory(keeping exists: (AppRoute) -> Bool) {
        func pruned(_ visits: [Visit]) -> [Visit] {
            visits.filter { exists($0.route) }.reduce(into: []) { kept, visit in
                if kept.last?.route != visit.route { kept.append(visit) }
            }
        }
        backStack = pruned(backStack)
        forwardStack = pruned(forwardStack)
        while backStack.last?.route == route { backStack.removeLast() }
        while forwardStack.last?.route == route { forwardStack.removeLast() }
    }

    /// Retarget both the visible route and history so Back/Forward cannot open
    /// the identity removed by a confirmed label merge.
    func retargetLabel(from sourceID: UUID, to destinationID: UUID) {
        let source = AppRoute.label(sourceID)
        let destination = AppRoute.label(destinationID)
        if route == source { route = destination }
        backStack = backStack.map { $0.route == source ? Visit(route: destination, scrollOffset: $0.scrollOffset) : $0 }
        forwardStack = forwardStack.map { $0.route == source ? Visit(route: destination, scrollOffset: $0.scrollOffset) : $0 }
        if returnedRoute == source { returnedRoute = nil }
    }

    func openTask(_ id: UUID?) {
        if contentReveal?.taskID != id { contentReveal = nil }
        openTaskID = id
    }

    func closeTask() {
        openTaskID = nil
        if contentReveal?.taskID != nil { contentReveal = nil }
    }

    /// The page on show is the route's new visit: back where `visit` left it,
    /// or from the top.
    private func startVisit(returning visit: Visit?) {
        scrollOffsets[route] = visit?.scrollOffset
        returnedRoute = visit?.scrollOffset == nil ? nil : route
    }

    private func trimHistory() {
        if backStack.count > 100 { backStack.removeFirst(backStack.count - 100) }
    }
}
