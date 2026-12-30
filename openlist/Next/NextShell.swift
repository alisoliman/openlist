//
//  NextShell.swift
//  openlist
//

import SwiftData
import SwiftUI

/// The whole main window: sidebar, toolbar, the routed screen, the details
/// card, the bottom bars and the capture, search and palette overlays.
struct NextShell: View {
    @Environment(AppEnvironment.self) private var env
    @Query(filter: TaskList.availablePredicate) private var allLists: [TaskList]
    @Query(filter: #Predicate<SidebarSection> { $0.mergedIntoID == nil }) private var sections: [SidebarSection]
    @Query private var labels: [TaskLabel]
    @Query(filter: #Predicate<Block> { $0.trashID == nil && $0.kindRaw == "task" }) private var tasks: [Block]
    @State private var overlays = NXOverlayState()
    @State private var chrome = NXWindowChrome()
    @State private var width: CGFloat = 0
    /// The width again, for the page's column, read apart from this body so
    /// a live resize doesn't draw the library again.
    @State private var room = NXPageRoomSource()

    var body: some View {
        let library = drawnLibrary()
        let style = env.workbench.style
        let showsSidebar = env.workbench.showsSidebar
        HStack(spacing: 0) {
            // Folded or hidden, the sidebar stays mounted with no width, so a
            // rename in progress keeps its draft and commits as it loses focus.
            // It's an inset card on the ground, 16pt in from the window's
            // edges and 14pt before the page.
            NextSidebar()
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { overlays.sidebarFrame = $0 }
                .padding(.vertical, NXShellMetrics.inset)
                .padding(.leading, NXShellMetrics.inset)
                .padding(.trailing, NXShellMetrics.gap)
                .frame(width: showsSidebar ? nil : 0, alignment: .trailing)
                .clipped()
                .disabled(!showsSidebar)
                .allowsHitTesting(showsSidebar)
                .accessibilityHidden(!showsSidebar)
            // The overlays centre on the main pane, and dim it.
            NXPageRoomReader(source: room, showsSidebar: showsSidebar, content: NextMain())
                .overlay { NXDatePanelLayer() }
                .overlay { NextOverlays(overlays: overlays) }
                // A sync conflict waiting, offered over Today or its task.
                .overlay { NXConflictLayer() }
                // With no sidebar to hold them, the traffic lights sit on the toolbar.
                .environment(\.nxTrafficLightsInset, showsSidebar || chrome.isFullScreen ? 0 : chrome.trailingEdge)
        }
        // Under ⌘K only the backdrop animates, leaving navigation and
        // restored scroll positions independent of the search panel.
        .modifier(NXSearchBackdrop(active: env.navigator.isSearchOpen && style.slides))
        .overlay { NXCommandLayer(overlays: overlays) }
        .overlay(alignment: .topTrailing) {
            if env.chatGPT.banner != nil {
                HandoffBanner(connection: env.chatGPT) { env.workbench.go(.handoffs) }
            }
        }
        .environment(\.nextLibrary, library)
        .environment(\.nxMeetingsToFile, meetingsToFile)
        .environment(\.nextStyle, style)
        .tint(style.controlTint)
        .background { NXGround() }
        // Over Focus, the traffic lights sit in its corner, as with no sidebar.
        .onChange(of: showsSidebar && (env.workbench.focus?.shrunk ?? true), initial: true) { _, shows in
            chrome.placement = shows ? .sidebar : .bar
        }
        .background { NXCommandHold(scope: .main) }
        .background { NextKeyMonitorHost(library: library, overlays: overlays) }
        .background { NXWindowChromeHost(chrome: chrome) }
        // The window's name, which VoiceOver, the Window menu and Mission
        // Control read: the crumb, as the toolbar shows it.
        .navigationTitle(NXCrumb.title(env: env, library: library))
        // Changes (⌘K, View ▸ Changes), on a view of its own: one sheet per view.
        .background {
            Color.clear.sheet(isPresented: Bindable(env.workbench).showsChanges) {
                NXChangesSheet()
                    .environment(env)
                    .environment(\.nextLibrary, library)
                    .environment(\.nextStyle, env.workbench.style)
            }
        }
        // File ▸ Empty Trash…'s question, as Trash's Hold to Empty Trash asks it.
        // Empty Trash is what the person chose, so it's the default, on
        // Return, and not in the destructive style (Alerts › Buttons).
        .sheet(isPresented: Bindable(env).confirmsEmptyingTrash) {
            NXConfirmationSheet(title: "Erase everything in Trash?", message: "This can’t be undone.",
                                confirm: "Empty Trash", isDestructive: false, returnConfirms: true, action: emptyTrash)
                .environment(env)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) {
            width = $0
            room.windowWidth = $0
            adaptSidebar()
        }
        .onChange(of: env.navigator.openTaskID) { adaptSidebar() }
        // Settings has the details' room while it's open.
        .onChange(of: env.navigator.route == .settings) { adaptSidebar() }
        // Shown by hand where there's room anyway, it folds for room again later.
        .onChange(of: env.workbench.isSidebarKeptOverRoom) { adaptSidebar() }
        .onChange(of: env.navigator.searchActivation) { landReveal() }
        // Back/Forward, reveals and deletions change the route without `go`.
        .onChange(of: env.navigator.route) {
            env.workbench.closeDatePanel()
            env.workbench.routeDidChange()
        }
        // Every Completed group opens as the new setting says, and an old
        // fold can't come back when the setting does.
        .onChange(of: env.settings.showsCompletedTasks) { env.workbench.completedFold = nil }
    }

    /// The library the window draws, left on the workbench for Task ▸ Move
    /// To and the List menu. Untracked there, so the write doesn't draw again.
    private func drawnLibrary() -> NextLibrary {
        // Meetings' notes waiting in the Inbox aren't lists to pick or file
        // into until they're filed themselves.
        let library = NextLibrary(lists: allLists.filter { !$0.waitsInInbox }, sections: sections, labels: labels, tasks: tasks)
        env.workbench.drawnLibrary = library
        return library
    }

    /// Meetings' notes waiting in the Inbox. Counted here, once for each
    /// library drawn, as finding them reads every list from the store.
    private var meetingsToFile: Int {
        allLists.contains(where: \.waitsInInbox) ? env.store.meetingsWaitingInInbox().count : 0
    }

    /// Everything in Trash erased, once confirmed, as Trash's Hold to empty
    /// Trash erases it; the notice says why when Trash can't be read.
    private func emptyTrash() {
        do { env.workbench.erase(try env.store.trashEntries().map(\.id)) }
        catch { env.store.trashError = "Trash could not be read. \(error.localizedDescription)" }
    }

    /// A reminder, a link or a search hit that opens a task lands as the
    /// design's search does: its row takes the focus, once the new screen is
    /// up so it scrolls there, and the task stays open in its details.
    private func landReveal() {
        let navigator = env.navigator, workbench = env.workbench
        guard let taskID = navigator.contentReveal?.taskID else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
            guard navigator.contentReveal?.taskID == taskID else { return }
            workbench.inspect(taskID)
        }
    }

    /// A narrow window gives the page the sidebar's room while the details
    /// card takes its right, and gets the sidebar back once the card closes
    /// or there's room again; a native extra. The card sits beside the page
    /// rather than over it, so what folding helps is the page's width beside
    /// the sidebar and the card. It folds only while the page would be
    /// narrower than 360pt, where past its margins rows show less than
    /// 280pt, and comes back 120pt wider, so a resize doesn't flip it. View ▸
    /// Hide Sidebar is separate, so this never shows a sidebar the user hid,
    /// and one the user showed again stays, until the card closes or there's
    /// room.
    private func adaptSidebar() {
        let workbench = env.workbench
        let inspecting = workbench.inspectedTaskID.flatMap { env.store.block(id: $0) }
            .map { $0.isTask && $0.trashID == nil } ?? false
        let room = width - NXShellMetrics.sidebarColumn
        let page = room - NXDetailsMetrics.taken(room: room)
        let roomy = !inspecting || page >= 480
        if roomy, workbench.isSidebarKeptOverRoom { workbench.isSidebarKeptOverRoom = false }
        var folded = workbench.isSidebarFoldedForRoom
        if inspecting && page < 360 && !workbench.isSidebarKeptOverRoom { folded = true }
        else if roomy { folded = false }
        guard folded != workbench.isSidebarFoldedForRoom else { return }
        if folded { endSidebarEditing() }
        withAnimation(NXMotion.layout(workbench.style, workbench.style.ease(280))) {
            workbench.isSidebarFoldedForRoom = folded
        }
    }

    /// Ends a rename in the sidebar as it folds, so the name is saved rather
    /// than left in a field nobody can see.
    private func endSidebarEditing() {
        if overlays.editsSidebarField() { overlays.host?.window?.makeFirstResponder(nil) }
    }
}

private struct NXSearchBackdrop: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        content.animation(NX.ease(180)) { $0.blur(radius: active ? 2 : 0) }
    }
}

/// Everything right of the sidebar: the page, and the details card beside
/// it (MacTask), which slides in from the trailing edge on a spring and out
/// the way it came, or fades with Reduce Motion.
private struct NextMain: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    /// The window's notices' height, which over Today moves them clear of the top.
    @State private var noticesHeight: CGFloat = 0

    private var workbench: Workbench { env.workbench }

    var body: some View {
        let inspected = workbench.inspectedTaskID.flatMap { env.store.block(id: $0) }.flatMap { $0.isTask && $0.trashID == nil ? $0 : nil }
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                // Every page draws its own title and +, from the window's
                // top: the bar takes no room, and keeps only Show Sidebar.
                NextToolbar()
                    .frame(height: 0, alignment: .top)
                ZStack {
                    VStack(spacing: 0) {
                        // The bar takes no room, so a notice keeps clear of
                        // the window's top, and of the traffic lights
                        // while the sidebar is hidden.
                        NextNotices()
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { noticesHeight = $0 }
                            .padding(.top, noticesHeight > 0
                                     ? (workbench.showsSidebar ? NXShellMetrics.inset : NXWindowChrome.barHeight) : 0)
                        NextRoutedScreen()
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .clipped()
                    }
                    // Over the hint line of a page that takes new tasks.
                    NXBottomBars(bottom: workbench.newTaskPlace() != nil ? NXNewTaskHints.height + 10 : 26)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .allowsHitTesting(workbench.tray != nil || !workbench.selection.isEmpty)
                        .zIndex(35)
                }
            }
            // A page that can't be as narrow as the card leaves it goes under
            // the card rather than pushing the window's sides out.
            .frame(minWidth: 0, maxWidth: .infinity)
            // The card sits beside the page, 24pt clear of its rows, which
            // keep their own width beside it.
            if let inspected {
                NXTaskDetailsCard(task: inspected)
                    .padding(.vertical, NXDetailsMetrics.vertical)
                    .padding(.trailing, NXDetailsMetrics.trailing)
                    .padding(.leading, -NXDetailsMetrics.overlap)
                    .transition(NXMotion.appearing(.move(edge: .trailing).combined(with: .opacity), style))
                    .zIndex(30)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Opening and closing slide; moving from one task to the next keeps
        // the card where it is and cross-fades what it shows.
        .animation(NXMotion.layout(style, NXMotion.smooth), value: inspected != nil)
    }
}

/// Where the window is, in words: the window's name.
enum NXCrumb {
    /// The page on show, after the section and the lists it's nested in.
    @MainActor
    static func text(for route: AppRoute, library: NextLibrary) -> String {
        let page: String = switch route {
        case let .list(id):
            if let list = library.list(id) {
                ([library.sectionTitle(for: list)] + library.hierarchy.ancestors(of: id).map(\.displayTitle) + [list.displayTitle])
                    .filter { !$0.isEmpty }.joined(separator: " › ")
            } else {
                "Lists"
            }
        case let .label(id): library.label(id).map { "Labels › #\($0.name)" } ?? "Labels"
        default: name(of: route, library: library) ?? ""
        }
        return page
    }

    /// The window's name: the crumb.
    @MainActor
    static func title(env: AppEnvironment, library: NextLibrary) -> String {
        text(for: env.navigator.route, library: library)
    }

    /// A page's own name, as Back names where it goes; nil for a list or
    /// label that's gone.
    @MainActor
    static func name(of route: AppRoute, library: NextLibrary) -> String? {
        switch route {
        case let .list(id): library.list(id)?.displayTitle
        case let .label(id): library.label(id).map { "#\($0.name)" }
        case .inbox: "Inbox"
        case .today: "Today"
        case .calendar: "Calendar"
        case .lists: "Lists"
        case .thisWeek: "This week"
        case .thisMonth: "This month"
        case .someday: "Someday"
        case .done: "Done"
        case let .query(text): NXTaskSearch(text, library: library).title
        case .activity: "Activity"
        case .handoffs: "Agents"
        case .trash: "Trash"
        case .settings: "Settings"
        }
    }
}

/// The window's notices, in one place under the toolbar: errors and warnings
/// that stay until dealt with. Everything else reports in the tray.
private struct NextNotices: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        VStack(spacing: 0) {
            NXStatusNotices()
            if env.localLinks.error != nil { LocalLinkNotice() }
            if env.store.labelMaintenanceError != nil { LabelMergeNotice() }
            ReminderNavigationNotice()
            // Successful trash and restore report in the tray; only failures stay pinned here.
            if env.store.trashError != nil { TrashNotice() }
        }
        // What the user's own action set off appears without a sound, so
        // VoiceOver hears each card as it appears, as it hears the tray; at
        // the tray's priority, so a failed Undo's or Restore's tray line and
        // its reason are both heard. Sync's warnings, which no action set
        // off, stay quiet.
        .onChange(of: env.store.editorNotice) { _, notice in announce(notice) }
        .onChange(of: env.store.actionError) { _, error in announce(error) }
        .onChange(of: env.store.persistenceError) { _, error in announce(error.map { "Changes are not saved. \($0)" }) }
        .onChange(of: env.store.trashError) { _, error in announce(error) }
        .onChange(of: env.store.labelMaintenanceError) { _, error in announce(error) }
        .onChange(of: env.localLinks.error?.localizedDescription) { _, error in announce(error.map { "Link unavailable. \($0)" }) }
        .onChange(of: env.reminderNavigation.unavailableMessage) { _, message in announce(message) }
    }

    private func announce(_ message: String?) {
        guard let message, NSApp.isActive else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
}

/// Picks the screen for the current route.
private struct NextRoutedScreen: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library

    var body: some View {
        let navigator = env.navigator
        Group {
            switch navigator.route {
            case .inbox:
                // Triage, as the design; shown as a document, the Inbox is the list document too.
                if navigator.documentOwnsEditorCommands, let inbox = library.inbox {
                    NextInboxDocumentScreen(inbox: inbox)
                } else {
                    NextInboxScreen()
                }
            case .today: NextTodayScreen()
            case .calendar: NextCalendarScreen()
            case .activity: NextActivityScreen()
            case .handoffs:
                if env.showsAgents {
                    HandoffsScreen()
                } else {
                    Color.clear.task { env.navigator.replace(with: .today) }
                }
            case .lists: NextListsGallery()
            case .thisWeek, .thisMonth, .someday: NextUpcomingScreen()
            case .done: NextResultsScreen(kind: .done)
            case let .query(text): NextResultsScreen(kind: .query(text))
            case .trash: NextTrashScreen()
            case .settings: NextSettingsScreen()
            case let .list(id):
                if let list = library.list(id) ?? env.store.list(id: id), list.meeting != nil {
                    // A meeting's notes, as MacMeeting draws them.
                    NXMeetingPage(list: list)
                } else if let list = library.list(id) ?? env.store.list(id: id) {
                    // Both presentations are the list document; Tasks shows only its tasks.
                    NextListScreen(list: list, tasksOnly: navigator.listViewMode(for: id) == .tasks)
                } else {
                    MissingContentView(message: "This list no longer exists.").modifier(NXNoRows())
                }
            case let .label(id):
                if let label = library.label(id) {
                    NextLabelScreen(label: label)
                } else {
                    MissingContentView(message: "This label no longer exists.").modifier(NXNoRows())
                }
            }
        }
        // Each page knows the route it's for, and publishes its rows only
        // while that's the route on show (`NXPageScroll`).
        .environment(\.nxPageRoute, navigator.route)
        .id(navigator.route)
    }
}

/// Screens without Next rows publish none, so J/K, ⌘A and the targets never
/// reach rows the screen before left behind. Switching a list to Document
/// keeps the route, so this runs on appear rather than on navigation.
private struct NXNoRows: ViewModifier {
    @Environment(AppEnvironment.self) private var env

    func body(content: Content) -> some View {
        content.onAppear {
            let workbench = env.workbench
            workbench.visibleIDs = []
            workbench.selection = []
            workbench.focusID = nil
        }
    }
}

// MARK: - Page scaffold

/// The scrolling page every screen sits in: 26/40/120 padding, the full
/// width beside the sidebar and the details card up to a reading measure, past which
/// the column is centred so a row's chips stay in reach of its title on a
/// wide display (Calendar, Lists and Activity use every point; see
/// `NXReadingColumn`), and what `NXPageScroll` does.
struct NXPage<Content: View>: View {
    /// The widest the column gets; nil fills the page.
    var measure: CGFloat? = NXPageMeasure.reading
    /// Row IDs in on-screen order, published for j/k and ⌘A.
    var rowIDs: [UUID] = []
    /// The room under the content, where the last rows can scroll up into;
    /// a page that fills the window to its foot keeps a margin instead.
    var bottomPadding: CGFloat = 120
    @ViewBuilder var content: () -> Content

    var body: some View {
        NXPageScroll(rowIDs: rowIDs, topMargin: 26, footerRoom: bottomPadding) {
            NXReadingColumnView(measure: measure.map { $0 + 80 }) {
                VStack(alignment: .leading, spacing: 0) {
                    content()
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 40)
            }
            .modifier(NXPageEntrance())
        }
    }
}

/// A page with several date ranges can choose where a new range
/// opens. Keep the user's position as its contents or scale change.
struct NXPageStart {
    let key: AnyHashable
    var offset: CGFloat = 0
}

/// A page's scroll view and what it does: a click-to-clear background,
/// scroll-to-focus, scrolling to what a search hit or link reveals in a list
/// document, and, as a native extra, the place Back and Forward return it
/// to. `NXPage` scrolls its column in it; Today scrolls its task groups in
/// it, beside a schedule that scrolls on its own.
struct NXPageScroll<Content: View>: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    /// Row IDs in on-screen order, published for j/k and ⌘A.
    let rowIDs: [UUID]
    let start: NXPageStart?
    /// Distance from the top of the page to its first line.
    let topMargin: CGFloat
    /// Room below the last row, clear of the page hints and selection bar.
    let footerRoom: CGFloat
    /// When supplied, short pages fill this height, including the margins.
    let fillHeight: CGFloat?
    /// The pointer rests on a part of the page that scrolls on its own, so
    /// the page holds still unless it's already scrolling: the part's own
    /// scrolling never runs on into the page's, as a scroll view in a
    /// scroll view doesn't elsewhere on the Mac.
    let yields: Bool
    /// Built once, so a page that lays it out again as the window resizes
    /// doesn't draw it again.
    let content: Content
    /// The reveal whose note card has laid out, so the page can scroll to it.
    @State private var visibleNoteRevealID: UUID?
    @State private var scrolling = false
    @State private var narrow = false
    /// The route the page was built for (`NextRoutedScreen`).
    @Environment(\.nxPageRoute) private var pageRoute

    /// Whether the page is still the one on show. A page on its way out,
    /// whose rows change or which appears late as it goes, never publishes
    /// them over the page that took its place: the Inbox's select bar would
    /// count Today's rows.
    private var isShown: Bool { pageRoute == nil || pageRoute == env.navigator.route }

    init(rowIDs: [UUID] = [], topMargin: CGFloat = NXShellMetrics.taskPageTop + NXShellMetrics.titleOffset,
         footerRoom: CGFloat = 120, fillHeight: CGFloat? = nil, yields: Bool = false, start: NXPageStart? = nil,
         @ViewBuilder content: () -> Content) {
        self.rowIDs = rowIDs
        self.start = start
        self.topMargin = topMargin
        self.footerRoom = footerRoom
        self.fillHeight = fillHeight
        self.yields = yields
        self.content = content()
    }

    /// A reveal in the list on show, the Inbox too, once search has stepped
    /// aside. Tasks reveal in their details instead.
    private var readyRevealID: UUID? {
        guard !env.navigator.isSearchOpen, let request = env.navigator.contentReveal,
              request.taskID == nil, env.navigator.shows(request.listID) else { return nil }
        return request.id
    }

    var body: some View {
        let workbench = env.workbench
        let narrowWidth = 460 + 2 * NXShellMetrics.pageSide + NXShellMetrics.inset
        let selecting = NXSelectionBar.shows(workbench, navigator: env.navigator)
        // Keep the window buttons clear by moving part of the page's
        // existing top margin outside the scrolling area.
        let topInset = workbench.showsSidebar ? 0 : NXWindowChrome.barHeight
        let bottomInset = selecting && footerRoom > 0 ? NXNewTaskHints.selectionHeight : footerRoom
        let scroll = NXMotion.layout(style, style.ease(180))
        ScrollViewReader { proxy in
            ScrollView {
                content
                    .padding(.top, max(0, topMargin - topInset))
                    .frame(minHeight: fillHeight.map { max(0, $0 - topInset - bottomInset) }, alignment: .top)
                    .background { NXPageBackground() }
                    .environment(\.nxPageScrolling, scrolling)
                    .environment(\.nxNarrowPage, narrow)
            }
            .padding(.top, topInset)
            // Use the scroll view's visible area for both keyboard focus
            // and selection. Bottom padding alone lets scrollTo stop under the bar.
            .safeAreaPadding(.bottom, bottomInset)
            // Measure the viewport, not the intrinsic width of its children.
            // Only crossing the breakpoint needs to redraw the controls.
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.size.width < narrowWidth
            } action: { narrow = $0 }
            .scrollIndicators(.automatic)
            .scrollDisabled(yields && !scrolling)
            .onScrollPhaseChange { _, phase in scrolling = phase.isScrolling }
            .modifier(NXScrollRestoration(revealing: readyRevealID != nil, start: start))
            .background { NXPageBackground() }
            .onChange(of: workbench.focusID) { _, id in
                guard let id, rowIDs.contains(id) else { return }
                withAnimation(scroll) { proxy.scrollTo(id) }
            }
            .onChange(of: workbench.selection) { old, new in
                guard isShown, selecting else { return }
                let added = new.subtracting(old)
                // A command-click leaves keyboard focus where it was. Reveal
                // only that row, without jumping on Select All or a range.
                guard added.count == 1, let id = added.first, rowIDs.contains(id) else { return }
                // The first pick also raises the footer. Wait for its inset.
                DispatchQueue.main.async {
                    guard workbench.selection.contains(id) else { return }
                    withAnimation(scroll) { proxy.scrollTo(id) }
                }
            }
            // The new-task row stays in view as it opens and moves on (MacNewTask).
            .onChange(of: workbench.shownNewTask?.place) { _, place in
                guard place != nil else { return }
                DispatchQueue.main.async {
                    guard workbench.shownNewTask?.place == place else { return }
                    withAnimation(scroll) { proxy.scrollTo(NXNewTaskCard.scrollID) }
                }
            }
            .onChange(of: rowIDs) { old, ids in
                guard isShown else { return }
                workbench.visibleIDs = ids
                // The focused row leaving, done once its dwell ends, moved to
                // another list or folded away, hands the focus to the row
                // beside it, so J and K go on from there, not from the top.
                if let id = workbench.focusID, old.contains(id), !ids.contains(id) {
                    workbench.focusID = Workbench.neighbour(of: id, leaving: Set(old).subtracting(ids), in: old)
                }
                // A row focused before it was drawn, like a line just added,
                // comes into view once it is.
                guard let id = workbench.focusID, ids.contains(id), !old.contains(id) else { return }
                withAnimation(scroll) { proxy.scrollTo(id) }
            }
            .task(id: readyRevealID) {
                guard readyRevealID != nil, let request = env.navigator.contentReveal else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                if request.revealsSummary(for: request.listID) {
                    proxy.scrollTo(ContentReveal.Anchor.listSummary(request.listID), anchor: .center)
                } else if let id = request.blockID, request.field == .note, visibleNoteRevealID == request.id {
                    proxy.scrollTo(ContentReveal.Anchor.blockNote(id), anchor: .center)
                } else if let id = request.blockID {
                    proxy.scrollTo(id, anchor: .center)
                } else {
                    proxy.scrollTo(ContentReveal.Anchor.pageHeader, anchor: .top)
                }
            }
            .onPreferenceChange(ContentRevealNoteReadyKey.self) { requestID in
                visibleNoteRevealID = requestID
                guard let requestID, requestID == readyRevealID,
                      let id = env.navigator.contentReveal?.blockID else { return }
                // The first scroll brings the line in; only then does the
                // note card under it exist to scroll to.
                proxy.scrollTo(ContentReveal.Anchor.blockNote(id), anchor: .center)
            }
        }
        .onAppear { if isShown { workbench.visibleIDs = rowIDs } }
    }
}

/// Only the page surface enters. Its controls, keyboard focus and restored
/// scroll position can update independently during the first frame.
struct NXPageEntrance: ViewModifier {
    @Environment(\.nextStyle) private var style
    @State private var appeared = false

    func body(content: Content) -> some View {
        let rise: CGFloat = appeared || !style.slides ? 0 : 4
        content
            .animation(style.slides ? style.ease(260) : NXMotion.fade) {
                $0.offset(y: rise).opacity(appeared ? 1 : 0)
            }
            .onAppear { appeared = true }
    }
}

/// A page's background, where a click clears the focus and the field being
/// edited, and closes the task open in the details card.
struct NXPageBackground: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        Color.clear.contentShape(Rectangle()).onTapGesture(perform: clear)
    }

    private func clear() {
        let workbench = env.workbench
        workbench.focusID = nil
        if workbench.inspectedTaskID != nil { env.navigator.closeTask() }
        NSApp.keyWindow?.makeFirstResponder(nil)
    }
}

enum NXPageMeasure {
    /// Wide enough that a window of the design's size never reaches it.
    static let reading: CGFloat = 1120
    /// The narrowest a column gets before it gives up its centring: 640pt
    /// of rows inside the page's 40pt margins.
    nonisolated static let readable: CGFloat = 720

    /// Where `NXReadingColumn` lays a column out in a page `width` wide that
    /// has `room` with no details card: centred in the room at most `measure`
    /// wide, and moved left only to keep a readable width.
    nonisolated static func column(measure: CGFloat?, room: CGFloat, width: CGFloat) -> (x: CGFloat, width: CGFloat) {
        guard let measure else { return (0, width) }
        let centred = max(0, (max(room, width) - measure) / 2)
        let x = min(centred, max(0, width - min(measure, readable)))
        return (x, max(0, min(measure, width - x)))
    }
}

/// The window's width, for the page's reading column.
@Observable @MainActor
final class NXPageRoomSource {
    var windowWidth: CGFloat = 0
}

/// Hands the main pane its page's room, the window's width less the
/// sidebar's. Only this reads the width, so a resize updates it and the
/// column, and the sidebar's slide moves a centred column with it.
private struct NXPageRoomReader<Content: View>: View {
    let source: NXPageRoomSource
    let showsSidebar: Bool
    let content: Content

    var body: some View {
        content.environment(\.nxPageRoom, max(0, source.windowWidth - (showsSidebar ? NXShellMetrics.sidebarColumn : 0)))
    }
}

/// `NXReadingColumn` with the room read here, so a change of room lays the
/// column out again without drawing the page's content again.
struct NXReadingColumnView<Content: View>: View {
    @Environment(\.nxPageRoom) private var room
    let measure: CGFloat?
    let content: Content

    init(measure: CGFloat?, @ViewBuilder content: () -> Content) {
        self.measure = measure
        self.content = content()
    }

    var body: some View {
        NXReadingColumn(measure: measure, room: room) { content }
    }
}

private struct NXPageRoomKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// The visible column after the sidebar, inspector and schedule.
    @Entry var nxNarrowPage = false

    /// The page’s width with no details card beside it, which its column centres in.
    var nxPageRoom: CGFloat {
        get { self[NXPageRoomKey.self] }
        set { self[NXPageRoomKey.self] = newValue }
    }

    /// The page is scrolling, so a part of it that scrolls on its own holds
    /// still meanwhile: a scroll stays with the scroll view it started in,
    /// as it does elsewhere on the Mac.
    @Entry var nxPageScrolling = false
    /// The route the routed screen was built for.
    @Entry var nxPageRoute: AppRoute? = nil
    /// Meetings' notes waiting in the Inbox, which its counts name with the captures.
    @Entry var nxMeetingsToFile = 0
}

/// Lays the page's padded column out at most `measure` wide, centred in the
/// `room` the page has with no details card. The card beside it takes its
/// width from the right: the column narrows where it stands, and moves left
/// only to keep a readable width, so the row just clicked stays under the
/// pointer. A page within the measure fills its width, as before.
private struct NXReadingColumn: Layout {
    let measure: CGFloat?
    let room: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        guard let width = proposal.width else { return child.sizeThatFits(proposal) }
        let column = column(in: width)
        let size = child.sizeThatFits(ProposedViewSize(width: column.width, height: proposal.height))
        return CGSize(width: width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        let column = column(in: bounds.width)
        child.place(at: CGPoint(x: bounds.minX + column.x, y: bounds.minY),
                    proposal: ProposedViewSize(width: column.width, height: bounds.height))
    }

    private func column(in width: CGFloat) -> (x: CGFloat, width: CGFloat) {
        NXPageMeasure.column(measure: measure, room: room, width: width)
    }
}

/// Back and Forward return a page to where it was left; any other arrival
/// opens it at the top, or on what a reveal shows. Its own view, so the
/// scroll position it keeps never redraws the page's content.
private struct NXScrollRestoration: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    /// A reveal is about to scroll the page to what it shows.
    let revealing: Bool
    let start: NXPageStart?
    @State private var position = ScrollPosition()
    /// The route the page reports its offset for, once it has opened where
    /// it should.
    @State private var route: AppRoute?

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, offset in
                guard let route, route == env.navigator.route else { return }
                env.navigator.rememberScrollOffset(offset, for: route)
            }
            .onAppear {
                let current = env.navigator.route
                let restored = env.navigator.takeScrollRestoration(for: current)
                if let offset = restored ?? start?.offset, !revealing {
                    position.scrollTo(y: offset)
                }
                route = current
            }
            .onChange(of: start?.key) {
                guard let start, route == env.navigator.route, !revealing else { return }
                position.scrollTo(y: start.offset)
            }
    }
}

/// Section title used on Lists, Activity, Settings and the
/// Inbox's triage card: 600 11/1, the caption step, on exact 11pt lines,
/// which trim SwiftUI's 14 from below, so a title that wraps stacks at 11 a
/// line. Raised by half the trim, one line inks where SwiftUI's would.
/// VoiceOver reads it as a heading.
struct NXCapsTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .accessibilityAddTraits(.isHeader)
            .font(.system(size: NXType.caption, weight: .semibold))
            .kerning(0.735)
            .textCase(.uppercase)
            .foregroundStyle(NX.textTertiary)
            .lineHeight(.exact(points: NXType.caption))
            .offset(y: (NXType.caption - NX.lineHeight(NXType.caption)) / 2)
    }
}

/// A section with nothing in it yet: its glyph, what it is in plain words,
/// and what will come to it and how, on a quiet panel, so an empty page
/// still says what it's for.
struct NXEmptyState: View {
    let icon: String
    let title: String
    let detail: String
    @State private var shown = false

    var body: some View {
        // 13/1.45: the extra leading between lines and, halved, around them.
        let leading = NXType.body * 1.45 - NX.lineHeight(NXType.body)
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: NXType.largeTitle, weight: .regular))
                .foregroundStyle(NX.ink(0.32))
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: NXType.headline, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(detail)
                    .font(.system(size: NXType.body))
                    .lineSpacing(leading)
                    .foregroundStyle(NX.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, leading / 2)
            }
            .frame(maxWidth: 520, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 24)
        .background(NX.ink(0.03), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .opacity(shown ? 1 : 0)
        .onAppear { withAnimation(NXMotion.fade) { shown = true } }
    }
}

/// A page with nothing on it, said in its middle as a Mac window says it:
/// the glyph large in a soft tile, what the page is for, and how things come
/// to it, centred.
struct NXCentredEmpty: View {
    let icon: String
    let title: String
    let detail: String
    @State private var shown = false

    var body: some View {
        let leading = NXType.body * 1.45 - NX.lineHeight(NXType.body)
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: NXGlyph.hero, weight: .regular))
                .foregroundStyle(NX.ink(0.45))
                .frame(width: 76, height: 76)
                .background(NX.ink(0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: NXType.display, weight: .medium))
                .foregroundStyle(NX.ink)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.system(size: NXType.body))
                .lineSpacing(leading)
                .multilineTextAlignment(.center)
                .foregroundStyle(NX.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .opacity(shown ? 1 : 0)
        .onAppear { withAnimation(NXMotion.fade) { shown = true } }
    }
}

/// The design's Trash box ("Trash is empty."), for the empty and failed
/// states of a page: 400 13/1.5, 34 pt in from a 1 pt dashed
/// border, radius 14, fading in when it appears.
struct NXDashedEmpty: View {
    let text: String
    @State private var shown = false

    var body: some View {
        // The extra leading between lines and, halved, above the first and below the last.
        let leading = NXType.body * 1.5 - NX.lineHeight(NXType.body)
        Text(text)
            .font(.system(size: NXType.body))
            .foregroundStyle(NX.textQuaternary)
            .multilineTextAlignment(.center)
            .lineSpacing(leading)
            .padding(.vertical, leading / 2)
            .frame(maxWidth: .infinity)
            // The border sits outside the design's 34 pt padding.
            .padding(35)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(NX.ink(0.14), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(NXMotion.fade) { shown = true } }
    }
}
