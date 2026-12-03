import SwiftUI

/// Regular-width iPad windows keep the library next to the current page.
/// The detail uses the same route stacks as the compact dock.
///
/// 0.5 s: a warm sidebar of places and lists down the left, the place on
/// show lit in its own colour; on a wide window's Today, the day's tasks and
/// its hours side by side (`PadToday`). The iPad is composed for its own
/// canvas rather than a phone's column stretched: someone planning at a desk
/// sees what to do and when in one view, and moves between lists without
/// losing their place.
struct PadWorkspace: View {
    @Binding var sidebarVisibility: NavigationSplitViewVisibility
    let trayBottom: CGFloat
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let environment = env
        let navigator = environment.navigator
        let tab = navigator.tab
        NavigationSplitView(columnVisibility: $sidebarVisibility) {
            PadSidebar()
                .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 360)
        } detail: {
            PhoneTabStack(tab: tab, env: environment)
                .id(tab)
                .environment(\.showsWorkspaceToolbar, true)
                .environment(\.olScrollToTop, navigator.scrollToTopRequests(for: tab))
                .overlay(alignment: .bottom) {
                    TrayHost(announces: navigator.sheet == nil && navigator.cover == nil)
                        .frame(maxWidth: OLMetrics.paperWidth)
                        .padding(.bottom, trayBottom)
                }
                // Capture hangs from under the bar's + as a popover, as
                // Calendar's new event does: over the page it came from,
                // beside the sidebar rather than over it, the keyboard below.
                // One anchor that's always in the window, whatever opened it
                // (the +, Say tasks, ⌘N, a link), rather than each page's
                // toolbar item, which a route can ask for before it's there.
                .overlay(alignment: .topTrailing) {
                    Color.clear
                        .frame(width: 44, height: 1)
                        .padding(.trailing, 14)
                        .modifier(PadCapturePopover())
                        .accessibilityHidden(true)
                }
        }
        .navigationSplitViewStyle(.balanced)
        // The glass sidebar floats over the page's own warm canvas rather
        // than the system's grey, so the two read as one surface.
        .background(OL.canvas.ignoresSafeArea())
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
struct PadToday<Single: View>: View {
    @ViewBuilder var single: Single
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style

    /// Two comfortable measures: Today's rows at 460 or more, the Timeline's
    /// week strip and hours at `companionWidth`.
    static var columnsWidth: CGFloat { 460 + 1 + companionWidth }
    static var companionWidth: CGFloat { 420 }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= Self.columnsWidth, env.navigator.todayMode == .list {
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
                        .frame(width: Self.companionWidth)
                }
            } else {
                single
            }
        }
        .animation(style.fading(.easeInOut(duration: 0.22)), value: env.navigator.todayMode)
    }
}

// MARK: - Toolbar

/// Each pushed page supplies these items to the detail navigation bar: Say
/// tasks in its own glass, then the + filled in the accent, the window's one
/// primary action as the dock's + is the phone's. Capture opens as a popover
/// under the + (`PadCapturePopover`).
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
    }

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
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
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            // Where the phone hides its dock for a page's own bar (Task
            // detail's Start working, Select's actions), the + steps back to
            // plain glass so the page's action stays the one filled.
            if navigator.showsScreenBar {
                newTask.buttonStyle(.glass)
            } else {
                newTask.buttonStyle(.glassProminent).tint(OL.accent)
            }
        }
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
/// the row on show sits in a soft wash of that colour, its glyph filled and
/// its name in semibold, so the selection reads without colour too. The
/// Inbox carries the dock's count to triage and each list its open count, as
/// a mail or reminders sidebar does.
private struct PadSidebar: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        List {
            Section {
                ForEach(PhoneTab.allCases) { tab in
                    placeRow(tab)
                }
                sidebarRow(route: .find(""), identifier: "sidebar.find", wash: Self.findIdentity.wash, label: "Find") { isSelected in
                    PadPlaceLabel(title: "Find", symbol: "magnifyingglass", tint: Self.findIdentity.text,
                                  isSelected: isSelected)
                }
                // Settings is a place too: its page in the detail column, lit
                // here, rather than a sheet over the place on show.
                sidebarRow(route: .settings, identifier: "sidebar.settings", wash: Self.settingsWash,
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

    /// Settings is the app's own, no screen's: a neutral wash, the open
    /// checkbox's warm grey through the surface as a place's colour is.
    static let settingsWash = OLColorPair.wash(OL.Pair.lineStrong).color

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
        let count = tab == .inbox ? inboxCount : 0
        return sidebarRow(route: root(for: tab), identifier: "sidebar.\(tab.rawValue)", wash: tab.identity.wash,
                          label: count > 0 ? "Inbox, \(count) to triage" : tab.title) { isSelected in
            PadPlaceLabel(title: tab.title, symbol: tab.symbol, tint: tab.identity.text, isSelected: isSelected) {
                if count > 0 {
                    Text(count > 99 ? "99+" : "\(count)")
                        .font(OLFont.badge.monospacedDigit())
                        .foregroundStyle(OL.onHighlight)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 22, minHeight: 20)
                        .background(OL.highlight, in: .capsule)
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
        case .inbox: .inbox
        case .lists: .lists
        case .work: .work
        }
    }

    private func listRows(_ lists: [TaskList]) -> some View {
        ForEach(library.outline(lists)) { row in
            let open = library.openCount(in: row.id)
            sidebarRow(route: .list(row.id), identifier: "sidebar.list.\(row.id.uuidString)",
                       wash: OLColorPair.listWash(row.list.accent.hex).color, label: row.list.displayTitle,
                       value: open > 0 ? "\(open) open" : nil) { isSelected in
                HStack(spacing: 12) {
                    OLListGlyph(icon: row.list.icon, accent: row.list.accent.color, size: 18)
                        .frame(width: 24)
                    Text(row.list.displayTitle)
                        .font(isSelected ? OLFont.rowTitleStrong : .body)
                        .foregroundStyle(OL.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if open > 0 {
                        Text("\(open)")
                            .font(.subheadline.monospacedDigit())
                            .fontDesign(.rounded)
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
        return Button { env.navigator.show(route) } label: {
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
                .foregroundStyle(tint)
                .frame(width: 24)
            Text(title)
                .font(isSelected ? OLFont.rowTitleStrong : .body)
                .foregroundStyle(OL.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            trailing
        }
    }
}

/// The selected row's capsule: the thing's wash (`OLColorPair.wash`), so its
/// colour shows while its glyph (its 4.5:1 words' tone) and its name in ink
/// stay readable on it.
private struct PadSelectionWash: View {
    let wash: Color
    let isSelected: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Capsule(style: .continuous)
            .fill(isSelected ? wash : .clear)
            .overlay {
                if isSelected && contrast == .increased {
                    Capsule(style: .continuous).strokeBorder(OL.line, lineWidth: 1)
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
