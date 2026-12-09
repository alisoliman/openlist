import SwiftUI
import UIKit

/// Regular-width iPad windows keep the library next to the current page.
/// The detail uses the same route stacks as the compact dock.
///
/// 0.5 s: a sidebar of places and lists down the left, the place on show
/// lit; on a wide window's Today, the day's tasks and its hours side by side
/// (`PadToday`), and a task opened beside the list it's in (`PadDetail`), in
/// either orientation. The iPad is composed for its own canvas rather than a
/// phone's column stretched: someone planning at a desk sees what to do and
/// when in one view, and moves between lists without losing their place.
///
/// A landscape window keeps the sidebar beside the page. A portrait one
/// gives the page the whole width, as a split view does by default there:
/// the sidebar starts hidden and comes in over the page (`.prominentDetail`),
/// from the bar's sidebar button or a swipe from the edge, and goes once a
/// place is picked, so Today has the width for its hours beside its tasks
/// there too, and a task the width for its column beside the page it came
/// from. Turned, the window starts afresh with its shape's default.
struct PadWorkspace: View {
    /// The screens' own bottom bars, for the tray to clear.
    let screenBars: OLScreenBars
    @Environment(PhoneEnvironment.self) private var env
    /// Portrait: the sidebar is out, over the page.
    @State private var sidebarOut = false
    /// Landscape: the sidebar was put away with its button.
    @State private var sidebarAway = false
    /// Where the bar's + is, for Capture's popover to hang under.
    @State private var captureAnchor = PadCaptureAnchor()

    /// The sidebar's width as the window opens it.
    static let sidebarWidth: CGFloat = 300

    var body: some View {
        let navigator = env.navigator
        // The window's shape before the split view is built, so it's built
        // once for it: a split view keeps its style for its life, so turning
        // the window builds it again, from the navigator's stacks.
        GeometryReader { proxy in
            let portrait = proxy.size.height > proxy.size.width
            // The window's, less the sidebar's beside it, not the page's,
            // which a task column narrows; measured from the window, as the
            // split view keeps only the views it hosts up to date.
            let sidebarInset = portrait || sidebarAway ? 0 : Self.sidebarWidth + 1
            let detailWidth = proxy.size.width - sidebarInset
            split(portrait: portrait)
                // The tray and Capture's anchor hang from the window rather
                // than from the detail's stack, which the split view hosts
                // itself and lays out from a zero frame on a pushed page, so
                // the toast drew off screen there. The tray keeps to the
                // detail, beside the sidebar.
                .overlay(alignment: .bottom) {
                    PadTrayHost(screenBars: screenBars, sidebarInset: sidebarInset)
                }
                // Capture hangs from under the bar's + as a popover, as
                // Calendar's new event does: over the page it came from,
                // beside the sidebar rather than over it, the keyboard below.
                // One anchor that's always in the window, whatever opened it
                // (the +, Say tasks, ⌘N, a link), rather than each page's
                // toolbar item, which a route can ask for before it's there:
                // placed under the + as the bar reports it (`PadCaptureAnchor`).
                .overlay { PadCaptureAnchorView(anchor: captureAnchor) }
                // Turned, the sidebar takes the new shape's default: beside
                // the page, or hidden until asked for.
                .onChange(of: portrait) {
                    sidebarOut = false
                    sidebarAway = false
                }
                // A place picked in the sidebar over the page, or reached any
                // other way while it's out (a link, a key), puts the sidebar
                // away, as picking in a split view's overlay does: the page
                // is what was asked for. Beside the page it stays.
                .onChange(of: PadShownPlace(navigator)) { sidebarOut = false }
                // The detail's width decides whether a task's page fits in a
                // column beside the page it came from, and how wide. The
                // dock's window clears it as the workspace goes
                // (`layoutChanged`).
                .onChange(of: PadTaskColumnMeasure.width(in: detailWidth), initial: true) { _, width in
                    navigator.taskColumnChanged(fits: width != nil, width: width ?? PadTaskColumnMeasure.ideal)
                }
        }
        .environment(captureAnchor)
        // The glass sidebar floats over the page's own canvas rather than
        // the system's grey, so the two read as one surface.
        .background(OL.canvas.ignoresSafeArea())
    }

    /// The sidebar beside the detail in landscape, over it in portrait.
    @ViewBuilder private func split(portrait: Bool) -> some View {
        let visibility = Binding<NavigationSplitViewVisibility>(
            get: { portrait ? (sidebarOut ? .all : .detailOnly) : (sidebarAway ? .detailOnly : .all) },
            set: { if portrait { sidebarOut = $0 != .detailOnly } else { sidebarAway = $0 == .detailOnly } })
        let split = NavigationSplitView(columnVisibility: visibility) {
            PadSidebar(picked: { sidebarOut = false })
                .navigationSplitViewColumnWidth(min: 260, ideal: Self.sidebarWidth, max: 360)
        } detail: {
            PadDetail(tab: env.navigator.tab)
        }
        if portrait {
            split.navigationSplitViewStyle(.prominentDetail)
        } else {
            split.navigationSplitViewStyle(.balanced)
        }
    }
}

/// What the sidebar's selection follows: the tab, its pages and Calendar's
/// days or hours, and not a draft being typed into Capture.
private struct PadShownPlace: Equatable {
    let tab: PhoneTab
    let path: [PhoneRoute]
    let showsTimeline: Bool

    @MainActor init(_ navigator: PhoneNavigator) {
        tab = navigator.tab
        path = navigator.path(for: navigator.tab)
        showsTimeline = navigator.calendarMode == .hours
    }
}

// MARK: - Detail and the task column

/// The detail column: the tab's stack, and beside it, where the window is
/// wide enough, the task opened from it (`PhoneNavigator.taskColumn`), as
/// the Mac's inspector sits beside its list, with the task's row lit in the
/// list (`olOpenTaskID`): an iPad in landscape or portrait. Narrower (an
/// iPad mini in portrait, Split View), the task's page pushes over the list
/// as on the phone: two columns there would leave neither a phone's
/// measure. The stacks are the phone's either way, so links, restoring and
/// rotating land the same.
private struct PadDetail: View {
    let tab: PhoneTab
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let environment = env
        PhoneTabStack(tab: tab, env: environment)
            .id(tab)
            .environment(\.showsWorkspaceToolbar, true)
            .environment(\.olScrollToTop, environment.navigator.scrollToTopRequests(for: tab))
    }
}

/// The tray over the detail, placed from what's on show as it changes: the
/// split view keeps only the views it hosts up to date, so this reads the
/// navigator, the screens' bars and the keyboard itself rather than being
/// handed a position once. It sits over the column it acts on: beside a task
/// column, over the page the task came from, which is left once the column
/// closes (a task trashed); on a wide Today, over the day's tasks rather than
/// across them and the hours. It clears a bar of the page's own (Select's,
/// Task detail's) by 12 pt, else sits 32 pt above the screen's edge.
private struct PadTrayHost: View {
    let screenBars: OLScreenBars
    /// The sidebar's width and its hairline, while it's beside the page.
    let sidebarInset: CGFloat
    @Environment(PhoneEnvironment.self) private var env
    @State private var isKeyboardUp = false
    @State private var bottomSafeArea: CGFloat = 20
    @State private var width: CGFloat = 0

    var body: some View {
        let navigator = env.navigator
        let column = navigator.showsTaskColumn
        let screenBar = (column ? !navigator.dockHiders.isEmpty : navigator.showsScreenBar) && !isKeyboardUp
        TrayHost(announces: navigator.sheet == nil && navigator.cover == nil && navigator.dateSheet == nil
                 && navigator.search == nil)
            .frame(maxWidth: OLMetrics.paperWidth)
            .frame(maxWidth: .infinity)
            .padding(.trailing, column ? navigator.taskColumnWidth + 1
                : besideToday ? PadToday<EmptyView>.companionWidth(in: width - sidebarInset) + 1 : 0)
            .padding(.leading, sidebarInset)
            .padding(.bottom, screenBar ? screenBars.trayLift : max(0, 32 - bottomSafeArea))
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
            .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.bottom) { bottomSafeArea = $0 }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                isKeyboardUp = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                isKeyboardUp = false
            }
    }

    /// Today's list with the Timeline beside it (`PadToday`).
    private var besideToday: Bool {
        let navigator = env.navigator
        return navigator.tab == .today && navigator.mainPath(for: .today).isEmpty
            && width - sidebarInset >= PadToday<EmptyView>.columnsWidth
    }
}

/// A page of the workspace's stack, with the task opened from it in a
/// column of its own beside it while it's the page on top, its row lit
/// (`olOpenTaskID`), as the Mac's inspector sits beside its list. The split
/// view hosts the detail's stack itself and keeps only the pages inside it
/// up to date, so the column is the top page's, laid out beside it, rather
/// than a view around the stack or an inspector, which a pushed page can't
/// present.
struct PadTaskColumnHost: ViewModifier {
    let tab: PhoneTab
    /// Nil for the tab's root.
    let page: PhoneRoute?
    let isWorkspace: Bool
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style

    func body(content: Content) -> some View {
        if isWorkspace {
            let navigator = env.navigator
            let column = navigator.mainPath(for: tab).last == page ? navigator.taskColumn(for: tab) : []
            HStack(spacing: 0) {
                content
                    .environment(\.olOpenTaskID, column.first?.taskID)
                if let root = column.first, let top = column.last {
                    Rectangle()
                        .fill(OL.line)
                        .frame(width: 1)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                    PadTaskColumn(root: root, top: top)
                        .frame(width: navigator.taskColumnWidth)
                        .transition(style.reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(style.fading(OLStyle.progress), value: column.first)
        } else {
            content
        }
    }
}

/// The task column: the top of the task pages opened beside the page (the
/// task, or its history), with a × for the task's way back
/// (`OLSidebarTopBar.closesColumn`); its history's back goes to the task.
/// Another task takes the column's place afresh, not as a push.
struct PadTaskColumn: View {
    let root: PhoneRoute
    let top: PhoneRoute
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let navigator = env.navigator
        PhoneScreen(route: top)
            .id(top)
            .environment(\.olSidebarTopBar, top == root
                ? OLSidebarTopBar(identifier: root.screenIdentifier, closesColumn: true) : nil)
            .environment(\.olCloseColumn, OLColumnClose { navigator.closeTaskColumn() })
            .environment(\.olOpenTaskID, nil)
            .background(OL.canvas.ignoresSafeArea())
            // The page's poster bleeds sideways to the screen's edges on a
            // phone; here the column's edges hold it, and only them.
            .clipShape(SideEdges())
    }

    /// The column's sides, open above and below, so the poster still runs up
    /// behind the bar and the status bar.
    private nonisolated struct SideEdges: Shape {
        func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: 0, dy: -2000)) }
    }
}

extension PhoneRoute {
    /// The task a task page shows.
    var taskID: UUID? {
        if case let .taskDetail(id) = self { return id }
        return nil
    }
}

// MARK: - Today on a wide window

/// Today on a window wide enough for two columns: its tasks, then a hairline,
/// then the Timeline's hours for the same day (or the day picked in its
/// week). The extra width is spent on the day's time, which a phone keeps a
/// switch away, so planning reads as one view: what's to do on the left,
/// when it fits on the right. Today's Timeline button still opens the
/// timeline across the whole window, and its switch comes back here.
/// Narrower, it's the phone's Today, list or timeline as its switch says.
///
/// An 11-inch iPad's portrait width, with the sidebar over the page rather
/// than beside it, holds the two as halves, each a phone's measure; wider,
/// the hours keep `companionWidth` and the tasks take the rest.
struct PadToday<Single: View>: View {
    @ViewBuilder var single: Single
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style

    /// The least that's two columns: the tasks at `primaryWidth`, a
    /// hairline, and the hours at `companionWidth`. An iPad's portrait
    /// width (820 or 834 pt) holds it; an iPad mini's (744) doesn't.
    static var columnsWidth: CGFloat { primaryWidth + 1 + companionWidth }
    /// The tasks' least: a phone's measure.
    static var primaryWidth: CGFloat { 390 }
    /// The Timeline's week strip and hours at their most.
    static var companionWidth: CGFloat { 420 }

    /// The hours' column in a detail `width` wide: half of it, up to
    /// `companionWidth`.
    static func companionWidth(in width: CGFloat) -> CGFloat {
        min(companionWidth, ((width - 1) / 2).rounded(.down))
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= Self.columnsWidth {
                HStack(spacing: 0) {
                    TodayScreen()
                        .environment(\.olPadColumn, .primary)
                    Rectangle()
                        .fill(OL.line)
                        .frame(width: 1)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                    TimelineScreen()
                        .environment(\.olPadColumn, .companion)
                        .frame(width: Self.companionWidth(in: proxy.size.width))
                }
            } else {
                single
            }
        }
    }
}

// MARK: - Toolbar

/// Each pushed page supplies these items to the detail navigation bar: Say
/// tasks in its own glass, then the + filled in the ink, the window's one
/// primary action as the dock's + is the phone's, at the bar's trailing
/// edge. It stays filled whatever the page shows, a task's Start working
/// beside it included, and only dims while it can't be used. With the system's sidebar button at its leading edge, they're all
/// the bar holds on every page: a page's own buttons (a list's Select and
/// ⋯, a task's × ☆ ⋯) sit in the page by its title, so the bar never grows a
/// cluster of four over the page. Capture opens as a popover under the +
/// (`PadCapturePopover`).
struct PadWorkspaceToolbar: ToolbarContent {
    let navigator: PhoneNavigator

    private var newTask: some View {
        Button {
            navigator.open(.capture(navigator.captureRequest))
        } label: {
            Label("New task", systemImage: "plus")
        }
        .accessibilityIdentifier("sidebar.capture")
        .disabled(!navigator.dockHiders.isEmpty)
        .modifier(PadCaptureAnchor.Reporter())
    }

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                var request = navigator.captureRequest
                request.listens = true
                navigator.open(.capture(request))
            } label: {
                Label("Say tasks", systemImage: "mic")
            }
            .accessibilityIdentifier("sidebar.voiceCapture")
            .disabled(!navigator.dockHiders.isEmpty)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            newTask.buttonStyle(.borderedProminent).tint(OL.accent)
        }
    }
}

/// Where the bar's + is in the window. The + puts a UIKit view in its
/// background (`Reporter`), read in the window's coordinates: in a bar item,
/// SwiftUI's `.global` is the item's own host's, not the window's. Every
/// page's + sits in the same place, and only the page on top has its + in
/// the window, so the last one in it is the one on show.
@Observable
@MainActor
final class PadCaptureAnchor {
    /// Bumped as the + moves, so the anchor is placed again.
    fileprivate var moves = 0
    @ObservationIgnored fileprivate weak var plus: UIView?

    /// The +'s glass in the window's coordinates: the system bar's 44 pt
    /// circle round the +'s centre; nil while no + is in the window.
    fileprivate var glass: CGRect? {
        _ = moves
        guard let plus, let window = plus.window else { return nil }
        let centre = plus.convert(CGPoint(x: plus.bounds.midX, y: plus.bounds.midY), to: window)
        return CGRect(x: centre.x - 22, y: centre.y - 22, width: 44, height: 44)
    }

    fileprivate func moved(_ view: UIView) {
        if view.window != nil {
            plus = view
        } else if plus === view {
            plus = nil
        }
        moves += 1
    }

    /// The + reports where it is from inside the bar's item.
    struct Reporter: ViewModifier {
        @Environment(PadCaptureAnchor.self) private var anchor: PadCaptureAnchor?

        func body(content: Content) -> some View {
            content.background {
                if let anchor { Probe(anchor: anchor).allowsHitTesting(false).accessibilityHidden(true) }
            }
        }
    }

    private struct Probe: UIViewRepresentable {
        let anchor: PadCaptureAnchor

        func makeUIView(context: Context) -> ProbeView {
            let view = ProbeView()
            view.anchor = anchor
            view.isUserInteractionEnabled = false
            return view
        }

        func updateUIView(_ view: ProbeView, context: Context) {
            view.anchor = anchor
        }
    }

    private final class ProbeView: UIView {
        weak var anchor: PadCaptureAnchor?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        /// Once the bar has placed its items, which it does after the
        /// item's own layout, and outside SwiftUI's update.
        private func report() {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                anchor?.moved(self)
            }
        }
    }
}

/// Capture's popover's anchor, laid over the window: a hairline the +'s
/// width along the bottom of the +'s glass. A popover leaves 8 pt between
/// its source and its arrow's point, so the arrow comes to a point 8 pt
/// clear of the button and the popover hangs below it rather than over the
/// + and the mic. Placed again as Capture opens, from where the + is
/// then; with no + in the window, where a bar's + sits: 14 pt in from the
/// trailing edge, its glass 8–52 pt below the top.
private struct PadCaptureAnchorView: View {
    let anchor: PadCaptureAnchor
    @Environment(PhoneEnvironment.self) private var env

    /// The arrow's point below the +'s glass.
    static let clearance: CGFloat = 8
    /// What a popover leaves between its source and its arrow's point
    /// (measured on iPadOS 27).
    static let popoverGap: CGFloat = 8

    var body: some View {
        // Read so the anchor is placed afresh as Capture opens.
        _ = env.navigator.sheet
        return GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            let button = anchor.glass?.offsetBy(dx: -origin.x, dy: -origin.y)
                ?? CGRect(x: proxy.size.width - 14 - 44, y: 8, width: 44, height: 44)
            Color.clear
                .frame(width: button.width, height: 1)
                .allowsHitTesting(false)
                .modifier(PadCapturePopover())
                .padding(.leading, max(0, button.minX))
                .padding(.top, max(0, button.maxY + Self.clearance - Self.popoverGap - 1))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityHidden(true)
    }
}

/// Capture in a popover from under the toolbar's +: the navigator's Capture
/// sheet, which the shell's own sheet leaves to this beside the sidebar.
/// Dismissing it is Capture's own (Cancel, or a tap outside that asks first
/// when there's a draft), as its sheet's is.
private struct PadCapturePopover: ViewModifier {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style

    /// The capture form's measure: its field and two rows of list chips,
    /// narrow enough to hang beside the + clear of the sidebar.
    static let width: CGFloat = 480

    func body(content: Content) -> some View {
        let navigator = env.navigator
        content.popover(item: Binding(get: { request(navigator) }, set: { if $0 == nil { navigator.dismissSheet() } }),
                        arrowEdge: .top) { request in
            CaptureScreen(request: request, draft: navigator.captureDraft, spoken: navigator.capturedSpoken)
                .frame(width: Self.width)
                .olSheet(grabber: false)
                .environment(env)
                .environment(\.phoneLibrary, library)
                .environment(\.olStyle, style)
                .environment(\.appClock, env.clock)
                // As the shell's sheet and cover: Reduce motion stills symbols.
                .symbolEffectsRemoved(style.reduceMotion)
        }
    }

    private func request(_ navigator: PhoneNavigator) -> CaptureRequest? {
        guard case let .capture(request) = navigator.sheet else { return nil }
        return request
    }
}

// MARK: - Sidebar

/// The places, then the person's lists by section. Each place's glyph wears
/// its screen's colour (`PhoneTab.identity`, the dock's), each list its own;
/// the place on show sits in the shell's one honey selection wash, as the
/// dock's tab does, and a list on show in a soft wash of the person's
/// colour, its glyph filled and its name in semibold, so the selection
/// reads without colour too. The
/// Inbox carries the dock's count to triage and each list its open count, as
/// a mail or reminders sidebar does.
private struct PadSidebar: View {
    /// A row was picked, the place on show's included: over the page, the
    /// sidebar goes.
    let picked: () -> Void
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        List {
            Section {
                ForEach(PhoneTab.allCases) { tab in
                    placeRow(tab)
                }
                inboxRow
                sidebarRow(route: .find(""), identifier: "sidebar.find", wash: Self.findIdentity.wash, label: "Find") { isSelected in
                    PadPlaceLabel(title: "Find", symbol: "magnifyingglass", tint: Self.findIdentity.text,
                                  isSelected: isSelected)
                }
                // Settings is a place too: its page in the detail column, lit
                // here, rather than a sheet over the place on show.
                sidebarRow(route: .settings, identifier: "sidebar.settings", wash: OL.selectionWash,
                           label: "Settings") { isSelected in
                    PadPlaceLabel(title: "Settings", symbol: "gearshape", tint: OL.muted, isSelected: isSelected)
                }
            }

            ForEach(library.sections) { section in
                let lists = library.lists(in: section)
                if !lists.isEmpty {
                    Section { listRows(lists) } header: { sectionHeader(section.displayTitle) }
                }
            }
            if !library.unsectioned.isEmpty {
                Section { listRows(library.unsectioned) } header: { sectionHeader("My lists") }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .containerBackground(Self.tone, for: .navigation)
        .navigationTitle("Openlist")
        .accessibilityIdentifier("ipad.sidebar")
    }

    /// The sidebar's page: halfway from the detail's canvas to a well, so it
    /// sits a step apart from the page beside it and stays warm, where the
    /// system's grey would read cold next to it. Words and glyphs hold their
    /// contrast on it as on both of those.
    static let tone = OLColorPair(
        light: OLColorPair.mix(OL.Pair.canvas.light, OL.Pair.sunken.light, 0.5),
        dark: OLColorPair.mix(OL.Pair.canvas.dark, OL.Pair.sunken.dark, 0.5)).color

    /// Find is the sidebar's fifth place: the collection's spare straw, so
    /// it neither borrows a screen's colour nor brick's near-red.
    static let findIdentity = OL.collection[4]

    /// The system sidebar's 44 pt row, its selection inset from the edges,
    /// and its content inset in the selection.
    static let rowInsets = EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8)
    static let rowPadding: CGFloat = 10

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(OLFont.groupHeader)
            .foregroundStyle(OL.muted)
            .textCase(nil)
    }

    private func placeRow(_ tab: PhoneTab) -> some View {
        sidebarRow(route: root(for: tab), identifier: "sidebar.\(tab.rawValue)", wash: tab.identity.wash,
                   label: tab.title) { isSelected in
            PadPlaceLabel(title: tab.title, symbol: tab.symbol, tint: tab.identity.text, isSelected: isSelected)
        }
    }

    /// The Inbox, first of the lists, with its count to file.
    private var inboxRow: some View {
        let count = inboxCount
        return sidebarRow(route: .inbox, identifier: "sidebar.inbox", wash: OL.selectionWash,
                          label: count > 0 ? "Inbox, \(count) to file" : "Inbox") { isSelected in
            PadPlaceLabel(title: "Inbox", symbol: "tray", tint: OL.ink, isSelected: isSelected) {
                if count > 0 {
                    Text(count > 99 ? "99+" : "\(count)")
                        .font(OLFont.badge.monospacedDigit())
                        .foregroundStyle(OL.onAccent)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 22, minHeight: 20)
                        .background(OL.accent, in: .capsule)
                        .contentTransition(.numericText())
                }
            }
        }
    }

    private var inboxCount: Int {
        library.inboxQueue(triage: env.triage, closing: env.actions.closing, now: env.now).count
    }

    private var selection: PhoneRoute? {
        let navigator = env.navigator
        for route in navigator.path(for: navigator.tab).reversed() {
            switch route {
            case .find: return .find("")
            case .settings: return .settings
            case .inbox: return .inbox
            case let .list(id):
                if let list = library.list(id), !list.isEffectivelyArchived { return route }
            default: break
            }
        }
        return root(for: navigator.tab)
    }

    private func root(for tab: PhoneTab) -> PhoneRoute {
        switch tab {
        case .today: .today
        case .lists: .lists
        case .calendar: .calendar
        }
    }

    private func listRows(_ lists: [TaskList]) -> some View {
        ForEach(library.outline(lists)) { row in
            let open = library.openCount(in: row.id)
            sidebarRow(route: .list(row.id), identifier: "sidebar.list.\(row.id.uuidString)",
                       wash: OL.selectionWash, label: row.list.displayTitle,
                       value: open > 0 ? "\(open) open" : nil) { isSelected in
                HStack(spacing: 12) {
                    PadListTile(icon: row.list.icon, accent: row.list.accent.color)
                    Text(row.list.displayTitle)
                        .font(isSelected ? OLFont.rowTitleStrong : .body)
                        .foregroundStyle(OL.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if open > 0 {
                        Text("\(open)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(OL.muted)
                            .contentTransition(.numericText())
                    }
                }
                .padding(.leading, CGFloat(min(row.depth, 3)) * 14)
            }
        }
    }

    /// A row that shows `route`, in a capsule of `wash` while it's on show.
    private func sidebarRow<Content: View>(route: PhoneRoute, identifier: String, wash: Color,
                                           label: String, value: String? = nil,
                                           @ViewBuilder content: (Bool) -> Content) -> some View {
        let isSelected = selection == route
        return Button {
            env.navigator.show(route)
            picked()
        } label: {
            content(isSelected)
                .padding(.horizontal, Self.rowPadding)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .contentShape(.hoverEffect, .capsule)
        }
        .buttonStyle(.plain)
        // A sidebar row's highlight under the pointer, in the selection's
        // capsule, as a system sidebar shows it.
        .hoverEffect(.highlight)
        .listRowInsets(Self.rowInsets)
        .listRowBackground(PadSelectionWash(wash: wash, isSelected: isSelected))
        .accessibilityLabel(label)
        .accessibilityValue(value ?? "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(identifier)
    }
}

/// A list's symbol or ring on a neutral tile, never its emoji: the
/// surface, a step up from the sidebar's grey and from the selection's,
/// with a hairline at its edge with Increase Contrast. 28 pt, so the row
/// keeps the system sidebar's 44 pt; the places' glyphs line up with it.
private struct PadListTile: View {
    let icon: String
    let accent: Color
    @Environment(\.colorSchemeContrast) private var contrast

    static let size: CGFloat = 28

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        OLListGlyph(icon: icon, accent: accent, size: 17, scalesWithText: false)
            .frame(width: Self.size, height: Self.size)
            .background(OL.surface, in: shape)
            .overlay { if contrast == .increased { shape.strokeBorder(OL.line, lineWidth: 1) } }
    }
}

/// A place's glyph in its colour beside its name, and whatever trails it.
private struct PadPlaceLabel<Trailing: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    let isSelected: Bool
    @ViewBuilder var trailing: Trailing

    init(title: String, symbol: String, tint: Color, isSelected: Bool,
         @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.isSelected = isSelected
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .symbolVariant(isSelected ? .fill : .none)
                .foregroundStyle(isSelected ? OL.accentText : tint)
                .frame(width: PadListTile.size)
            Text(title)
                .font(isSelected ? OLFont.rowTitleStrong : .body)
                .foregroundStyle(OL.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            trailing
        }
    }
}

/// The selected row's capsule: the shell's selection wash for a place, a
/// list's own colour's wash for a list, with its glyph (its 4.5:1 words'
/// tone) and its name in ink readable on either.
private struct PadSelectionWash: View {
    let wash: Color
    let isSelected: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(isSelected ? wash : .clear)
            .overlay {
                if isSelected && contrast == .increased {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(OL.line, lineWidth: 1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 1)
    }
}

// MARK: - Columns

/// Which column of a composed iPad page a screen is in: the whole detail
/// (`.full`), the main column (`.primary`) or the column beside it
/// (`.companion`). A screen in a column can drop what its neighbour already
/// shows: the Timeline beside Today needs neither Today's title nor the
/// switch back to the list.
enum OLPadColumn: Hashable {
    case full, primary, companion
}

extension EnvironmentValues {
    /// The split detail uses the system bar for the sidebar toggle and capture.
    @Entry var showsWorkspaceToolbar = false
    /// Where the screen is on a composed iPad page (`PadToday`).
    @Entry var olPadColumn: OLPadColumn = .full
}
