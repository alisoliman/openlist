//
//  OLScreen.swift
//  OpenlistiOS
//

import SwiftUI

// MARK: - C1 Screen scaffold

/// A one-shot jump handled by the reader that owns the page scroll.
/// The same heading can be requested again after scrolling by hand.
struct OLPageJump {
    let token = UUID()
    let target: AnyHashable?
}

/// A screen's scroll (`.scroll`): the canvas, 20 pt gutters, the top bar just
/// under the status bar, and 40 pt below the last card, above the dock on a
/// tab's page (`olDockRoom`, the rows fading as they go under it) or else
/// the screen's edge.
///
/// The design draws its top bar in the content, where it scrolls with the
/// page. Once the page scrolls, a compact bar takes the top bar's place under
/// the status bar (`OLCompactBar`), as a navigation bar's inline state does:
/// the way back as a chevron and the top bar's own buttons as soon as the
/// top bar would go under it, and the page's title inline once its large
/// title is more than half under it, on the system's bar material, so
/// nothing smears under the status bar. At rest the page is as
/// drawn. In the iPad's main column (`olPadPages`) the page takes the
/// `Pad` artboard's measure: its gutters, a wider column and room under its
/// last row for the + over it.
/// Swiping back uses `Platform/SwipeBack.swift`. VoiceOver's escape gesture
/// goes back or closes the sheet or cover unless the screen supplies its own
/// `escape` action.
struct OLScreen<TopBar: View, Content: View>: View {
    var identifier: String?
    /// Dashboard or utility (`OLSurfaceMode`): which page it draws on, and
    /// which card `olCard()` draws inside it.
    var mode: OLSurfaceMode = .utility
    var scrolls = true
    var jump: OLPageJump?
    var escape: (() -> Void)?
    @ViewBuilder var topBar: TopBar
    @ViewBuilder var content: Content
    @Environment(\.olDockRoom) private var dockRoom
    @Environment(\.olScrollToTop) private var scrollToTop
    @Environment(\.olStyle) private var style
    @Environment(\.olPadPages) private var padPages
    @Environment(\.padKeys) private var padKeys
    @Environment(\.olPadPlusRoom) private var plusRoom
    @Environment(\.olSidebarTopBar) private var sidebarTopBar
    @Environment(\.olCloseColumn) private var closeColumn
    @Environment(\.isPresented) private var isPresented
    @Environment(\.olZoomDepth) private var zoom
    @Environment(\.dismiss) private var dismiss
    @Environment(\.phoneSelection) private var selection
    @Environment(\.olSelectionScope) private var selectionScope
    @Environment(\.olPullToSearch) private var pullToSearch
    /// How far the page is pulled down past its top, for search.
    @State private var pull: CGFloat = 0
    /// The page's title and way back, from its own `OLTitle` (or
    /// `olScreenTitle`) and `OLBackButton`, for the compact bar.
    @State private var titleMark: OLScreenTitleMark?
    @State private var back: OLScreenBack?
    /// How far the compact bar has come: not at all, its chevron, or its
    /// chevron and title.
    @State private var bar = OLCompactBar.Phase.rest

    init(identifier: String? = nil, mode: OLSurfaceMode = .utility, scrolls: Bool = true,
         jump: OLPageJump? = nil, escape: (() -> Void)? = nil,
         @ViewBuilder topBar: () -> TopBar, @ViewBuilder content: () -> Content) {
        self.identifier = identifier
        self.mode = mode
        self.scrolls = scrolls
        self.jump = jump
        self.escape = escape
        self.topBar = topBar()
        self.content = content()
    }

    var body: some View {
        Group {
            if scrolls {
                // A reader rather than a bound position, which would redraw
                // the page as it scrolls and break off a row's swipe.
                ScrollViewReader { proxy in
                    ScrollView {
                        column.id(Self.top)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    // Only a crossing redraws the screen, not each point
                    // scrolled, which would break off a row's swipe.
                    .onScrollGeometryChange(for: OLCompactBar.Phase.self) { [barOffset, titleOffset] geometry in
                        let scrolled = geometry.contentOffset.y + geometry.contentInsets.top
                        return scrolled <= barOffset ? .rest : scrolled > titleOffset ? .title : .back
                    } action: { _, phase in
                        bar = phase
                    }
                    .onChange(of: jump?.token) {
                        guard let jump else { return }
                        withAnimation(style.animation(OLStyle.progress)) {
                            proxy.scrollTo(jump.target ?? AnyHashable(Self.top), anchor: .top)
                        }
                    }
                    // The tab on show tapped again at its root, as a tab bar does.
                    .onChange(of: scrollToTop) {
                        withAnimation(style.animation(OLStyle.progress)) { proxy.scrollTo(Self.top, anchor: .top) }
                    }
                    .modifier(PullToSearch(pull: $pull, open: selecting ? nil : pullToSearch?.open))
                    // The iPad's arrow keys moved onto a row: in view, as
                    // little scrolled as it takes.
                    .onChange(of: isPadPage ? padKeys?.reveals : nil) {
                        guard let id = padKeys?.revealID else { return }
                        withAnimation(style.animation(OLStyle.snappy)) { proxy.scrollTo(id) }
                    }
                }
            } else {
                column.frame(maxHeight: .infinity, alignment: .top)
            }
        }
        // The dock's room and 16 pt: the last card comes to rest 56 pt above
        // the dock, clear of the fade below. In the iPad's main column, clear
        // of the + over the page.
        .safeAreaPadding(.bottom, dockRoom > 0 ? dockRoom + 16 : isPadPage ? plusRoom : 0)
        // In the iPad's main column the page starts under the sidebar's top
        // (`PadLayout.mainTop`), and scrolls up under the status bar.
        .safeAreaPadding(.top, pageTopInset)
        // Rows going under the dock fade into the page over the 48 pt above
        // its top, so none rests half legible under its glass or peeks
        // between the bar and the +.
        .overlay(alignment: .bottom) {
            if dockRoom > 0 { DockBackground(page: mode.page, dockRoom: dockRoom) }
        }
        .overlayPreferenceValue(OLScreenTrailingKey.self, alignment: .top) { trailing in
            if barPhase != .rest {
                Group {
                    if selecting, let selection {
                        // Scrolled, the selection's bar stays at the top.
                        OLCompactBar(title: nil, back: nil,
                                     trailing: AnyView(OLSelectionHeader(count: selection.count) { selection.end() }
                                        .padding(.horizontal, OLCompactBar.buttonOutset)),
                                     isPadPage: isPadPage)
                    } else {
                        OLCompactBar(title: barPhase == .title ? titleMark?.text : nil, back: back, trailing: trailing?.view,
                                     isPadPage: isPadPage)
                    }
                }
                .opacity(zoom.map { $0.leads ? 1 : 0 } ?? 1)
                .transition(.opacity)
            }
        }
        // Selecting, a finger drawn down the right edge picks every row it
        // passes, a tick each (`PhoneSelect`).
        .overlay(alignment: .trailing) {
            if selecting, let selection { OLSelectionEdge(selection: selection) }
        }
        .transformPreference(OLScreenTrailingKey.self) { $0 = nil }
        .animation(style.fading(OLStyle.press), value: barPhase)
        .background { if zoom == nil { OLGround().ignoresSafeArea() } }
        .environment(\.olSurfaceMode, mode)
        .toolbar(.hidden, for: .navigationBar, .bottomBar)
        .modifier(ScreenIdentifier(identifier: identifier))
        // Pulling down is a gesture; VoiceOver searches from here too.
        .accessibilityActions {
            if let pullToSearch, !selecting { Button("Search") { pullToSearch.open() } }
        }
        .accessibilityAction(.escape) {
            if let escape { escape() } else if let closeColumn = ownTopBar?.closesColumn == true ? closeColumn : nil {
                closeColumn()
            } else if isPresented { dismiss() }
        }
    }

    /// This page is the one selecting.
    private var selecting: Bool { selection?.isSelecting(in: selectionScope) == true }

    /// The workspace's word on this screen's own top bar, not a sheet's
    /// screen presented from it, which inherits the value.
    private var ownTopBar: OLSidebarTopBar? {
        sidebarTopBar?.identifier == identifier ? sidebarTopBar : nil
    }

    private static var top: String { "OLScreen.top" }

    /// This screen is a page of the iPad's main column, not a sheet's.
    private var isPadPage: Bool { identifier.map(padPages.contains) ?? false }

    /// The compact bar's phase on show: a phone's page that scrolls, with a
    /// title or a way back to pin.
    private var barPhase: OLCompactBar.Phase {
        scrolls && (titleMark != nil || back != nil) ? bar : .rest
    }

    // Title markers are measured inside the page. The iPad's extra top
    // inset scrolls away before the large title reaches the compact bar.
    private var pageTopInset: CGFloat { isPadPage ? PadLayout.mainTop : 0 }

    /// How far the page scrolls before the compact bar comes up: until the
    /// top bar's foot would pass under it (the way back's, or on a page with
    /// none, its title's, which sits in the top bar or under it).
    private var barOffset: CGFloat {
        (back?.bottom ?? titleMark?.bottom).map { max(1, pageTopInset + $0 - OLCompactBar.height) } ?? .infinity
    }

    /// Before the bar shows the title too: until the large title is more
    /// than half under it, so a page that can't scroll it wholly away still
    /// names itself.
    private var titleOffset: CGFloat {
        titleMark.map { max(1, pageTopInset + $0.middle - OLCompactBar.height) } ?? .infinity
    }

    /// An opaque edge keeps scrolling rows from showing beneath the dock.
    private struct DockBackground: View {
        let page: Color
        let dockRoom: CGFloat

        var body: some View {
            page.frame(height: dockRoom)
                .background(page.ignoresSafeArea(edges: .bottom))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Only this screen's own bar takes the sidebar's role: not a
            // sheet's screen presented from it, which inherits the value.
            topBar.environment(\.olSidebarTopBar, ownTopBar)
                .opacity(zoom.map { $0.leads ? 1 : 0 } ?? 1)
            // A page that draws its bar in its content (Task detail's poster)
            // still closes the iPad's task column with it.
            Group {
                content
                if selecting { OLSelectionHint().transition(.opacity) }
            }
            .environment(\.olSidebarTopBar, ownTopBar?.closesColumn == true ? ownTopBar : nil)
                .scaleEffect(zoom?.scale ?? 1, anchor: .top)
                .opacity(zoom?.share ?? 1)
        }
        .foregroundStyle(OL.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, isPadPage ? PadLayout.pageLeading : OLMetrics.gutter)
        .padding(.trailing, isPadPage ? PadLayout.pageTrailing : OLMetrics.gutter)
        .frame(maxWidth: isPadPage ? PadLayout.paperWidth : OLMetrics.paperWidth)
        .frame(maxWidth: .infinity)
        // The parts drawn at the iPad's measure (its title, Up next, rows);
        // a screen inside this one decides its own.
        .environment(\.olPadMetrics, isPadPage)
        .transformEnvironment(\.olRowDensity) { if isPadPage, $0 == .today { $0 = .padToday } }
        .padding(.top, OLMetrics.screenTop)
        .padding(.bottom, OLMetrics.screenBottom)
        // Where the title and the way back are, measured from the scroll's
        // top, which scrolling doesn't move.
        .coordinateSpace(.named(OLScreenTitleMark.space))
        // The covered top bar's way back and buttons leave VoiceOver (and
        // the tests) the compact bar's, the ones on show.
        .environment(\.olTopBarCovered, barPhase != .rest)
        .onPreferenceChange(OLScreenTitleKey.self) { titleMark = $0 }
        .onPreferenceChange(OLScreenBackKey.self) { back = $0 }
        // A screen inside this one (a column's) keeps its title to itself.
        .transformPreference(OLScreenTitleKey.self) { $0 = nil }
        .transformPreference(OLScreenBackKey.self) { $0 = nil }
    }
}

extension OLScreen where TopBar == EmptyView {
    init(identifier: String? = nil, mode: OLSurfaceMode = .utility, scrolls: Bool = true, escape: (() -> Void)? = nil,
         @ViewBuilder content: () -> Content) {
        self.init(identifier: identifier, mode: mode, scrolls: scrolls, escape: escape, topBar: { EmptyView() },
                  content: content)
    }
}

// MARK: - Compact bar

/// The page's title, where its middle is in the screen's scroll: put there by
/// `OLTitle` at a page's size, or by `olScreenTitle` on a title drawn
/// another way (Task detail's field). The first in the page wins.
nonisolated struct OLScreenTitleMark: Equatable {
    let text: String
    let middle: CGFloat
    let bottom: CGFloat

    static let space = "OLScreen.column"
}

nonisolated struct OLScreenTitleKey: PreferenceKey {
    static var defaultValue: OLScreenTitleMark? { nil }
    static func reduce(value: inout OLScreenTitleMark?, nextValue: () -> OLScreenTitleMark?) {
        if value == nil { value = nextValue() }
    }
}

/// The page's way back (`OLBackButton`), for the compact bar's chevron: the
/// same action, under the same name, and where its foot is in the scroll.
/// Equal by name and place, as its action is the same pop whatever the page
/// draws.
nonisolated struct OLScreenBack: Equatable {
    let title: String
    let bottom: CGFloat
    let action: () -> Void
    /// The way back's glyph, and its name and identifier where they aren't
    /// "Back to …" (an iPad task column's ×, "Close").
    var symbol = "chevron.left"
    var label: String?
    var identifier: String?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title && lhs.bottom == rhs.bottom && lhs.symbol == rhs.symbol && lhs.label == rhs.label
            && lhs.identifier == rhs.identifier
    }
}

nonisolated struct OLScreenBackKey: PreferenceKey {
    static var defaultValue: OLScreenBack? { nil }
    static func reduce(value: inout OLScreenBack?, nextValue: () -> OLScreenBack?) {
        if value == nil { value = nextValue() }
    }
}

/// The page's top bar's own buttons (`OLTopBar`'s trailing), for the
/// compact bar to carry while it covers them, as a navigation bar keeps its
/// items when its title goes inline.
nonisolated struct OLScreenTrailing {
    let view: AnyView
}

nonisolated struct OLScreenTrailingKey: PreferenceKey {
    static var defaultValue: OLScreenTrailing? { nil }
    static func reduce(value: inout OLScreenTrailing?, nextValue: () -> OLScreenTrailing?) {
        if value == nil { value = nextValue() }
    }
}

extension View {
    /// Marks this view as the page's title, for the compact bar `OLScreen`
    /// pins once it has scrolled away. `OLTitle` at a page's size does it
    /// itself.
    func olScreenTitle(_ text: String) -> some View {
        modifier(OLScreenTitleMarker(text: text))
    }
}

private struct OLScreenTitleMarker: ViewModifier {
    let text: String
    @State private var frame = CGRect.zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(OLScreenTitleMark.space)) } action: {
                frame = $0
            }
            .preference(key: OLScreenTitleKey.self,
                        value: OLScreenTitleMark(text: text, middle: frame.midY, bottom: frame.maxY))
    }
}

/// `OLBackButton`'s word to its screen: its name, action and foot.
private struct OLScreenBackMarker: ViewModifier {
    let title: String
    let action: () -> Void
    @State private var bottom: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(OLScreenTitleMark.space)).maxY } action: {
                bottom = $0
            }
            .preference(key: OLScreenBackKey.self, value: OLScreenBack(title: title, bottom: bottom, action: action))
    }
}

/// The bar a phone's page pins under the status bar once it scrolls: the
/// way back as a chevron and the top bar's own buttons, and once the serif
/// title is more than half under it, the title inline in 17 pt semibold, on
/// the system's bar material with a hairline under it, as a navigation
/// bar's inline state is. It holds at the largest standard text size, as
/// the system's bars do, and its chevron offers the Large Content Viewer;
/// the page's own title, in the scroll, still grows to AX5.
struct OLCompactBar: View {
    let title: String?
    let back: OLScreenBack?
    var trailing: AnyView?
    /// In the iPad's main column: its gutters and column.
    var isPadPage = false
    @Environment(\.displayScale) private var displayScale
    /// The trailing buttons' width, which the title clears on both sides
    /// so it stays centred.
    @State private var trailingWidth: CGFloat = 0

    static let height: CGFloat = 44
    static let buttonOutset: CGFloat = 10

    /// Not up; up with the way back; up with the title too.
    nonisolated enum Phase: Equatable {
        case rest, back, title
    }

    var body: some View {
        ZStack {
            if let title {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(OL.ink)
                    .lineLimit(1)
                    .padding(.horizontal, max(44, trailingWidth) + 8)
                    // VoiceOver has the page's own title, a header, in the scroll.
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
            HStack(spacing: 0) {
                if let back {
                    Button { back.action() } label: {
                        Image(systemName: back.symbol)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(OL.accentText)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(OLPressStyle())
                    .accessibilityLabel(back.label ?? "Back to \(back.title)")
                    .accessibilityIdentifier(back.identifier ?? "", isEnabled: back.identifier != nil)
                    .accessibilityShowsLargeContentViewer {
                        Label(back.label ?? back.title, systemImage: back.symbol)
                    }
                }
                Spacer(minLength: 0)
                if let trailing {
                    HStack(spacing: 0) { trailing }
                        .onGeometryChange(for: CGFloat.self, of: \.size.width) { trailingWidth = $0 }
                }
            }
        }
        .foregroundStyle(OL.ink)
        .frame(minHeight: Self.height)
        .padding(.leading, (isPadPage ? PadLayout.pageLeading : OLMetrics.gutter) - Self.buttonOutset)
        .padding(.trailing, (isPadPage ? PadLayout.pageTrailing : OLMetrics.gutter) - Self.buttonOutset)
        .frame(maxWidth: isPadPage ? PadLayout.paperWidth : OLMetrics.paperWidth)
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .background {
            Rectangle()
                .fill(OL.surface)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(OL.line).frame(height: 1 / displayScale)
                }
                .ignoresSafeArea(edges: .top)
        }
    }
}

/// The design's layout constants, in points.
enum OLMetrics {
    /// Screen edge padding: the design canvas's 20 pt, its content another
    /// 4 pt in (`contentInset`).
    static let gutter: CGFloat = 20
    /// The canvas's text and rows sit 4 pt inside the gutter its cards and
    /// pills reach (`padding: 0 4px`).
    static let contentInset: CGFloat = 4
    /// A page's large title: 34 pt bold.
    static let titleSize: CGFloat = 34
    /// The maximum width of the reading column, including its gutters.
    static let paperWidth: CGFloat = 760
    /// Between the status bar and the top bar: the design's 54 less the
    /// status bar it drew.
    static let screenTop: CGFloat = 2
    /// Below the last card, above the dock (or the screen's bottom edge).
    static let screenBottom: CGFloat = 40
    /// Header to the first card.
    static let headerGap: CGFloat = 16
    /// Between stacked cards.
    static let cardGap: CGFloat = 12
    /// Between groups (`.group`).
    static let groupGap: CGFloat = 24
    /// A card's corners: the canvas's iPhone cards are 22–24 pt; a note's
    /// card and smaller rows 16 (`noteRadius`).
    static let cardRadius: CGFloat = 22
    static let noteRadius: CGFloat = 16
    /// Inside a card (`OLCard`).
    static let cardPadding: CGFloat = 16
    /// A list row.
    static let rowHeight: CGFloat = 54
    /// A monogram or glyph circle in a row, and on a poster.
    static let monogram: CGFloat = 44
    static let posterMonogram: CGFloat = 120
    /// A poster's round action button (call, message).
    static let posterAction: CGFloat = 58
    /// The dock's bar: 60 high, 28 above the screen's bottom edge; the +
    /// is a 60 pt circle.
    static let dockHeight: CGFloat = 60
    static let dockBottom: CGFloat = 28
    /// A tray over a screen's own 56–64 pt bottom bar (Task detail's actions,
    /// Select's bulk bar, Triage's buttons): 12 pt above it.
    static let trayAboveScreenBar: CGFloat = 76

    /// Extra indentation distinguishes deeper task branches while leaving room for titles.
    static func taskIndent(_ depth: Int) -> CGFloat {
        depth > 0 ? 34 + CGFloat(min(depth - 1, 2)) * 12 : 0
    }
}

/// A screen on one of two depths a pinch moves between (Calendar's days
/// and hours, `CalendarZoom`): how much of it shows, how its content is
/// scaled, and whether its header is the one on show. The header neither
/// scales nor fades with the content, and only one shows, so the title
/// stays put and never doubles; the ground is the zoom's, drawn once.
struct OLZoomDepth: Equatable {
    var share: Double
    var scale: CGFloat
    var leads: Bool
}

extension EnvironmentValues {
    /// Set on each of a pinch zoom's two screens (`OLZoomDepth`).
    @Entry var olZoomDepth: OLZoomDepth?
    /// How far the dock sits below the bottom safe area's edge: 28 pt above
    /// the screen's, into the home indicator's room. Bars that take the
    /// dock's place (Select's, Task detail's) drop the same way.
    @Entry var olDockDrop: CGFloat = 0
    /// The dock's room over a tab's pages, above the bottom safe area. Set
    /// here rather than as the root's inset, which a tab's navigation stack
    /// doesn't pass on to its scroll views.
    @Entry var olDockRoom: CGFloat = 0
    /// Changes each time the tab's root page is asked to scroll to its top.
    @Entry var olScrollToTop = 0
    /// Set by the iPad's workspace on the page its sidebar has lit, and on
    /// the task page in its task column.
    @Entry var olSidebarTopBar: OLSidebarTopBar?
    /// Closes the iPad's task column: its page's ×, and VoiceOver's escape.
    @Entry var olCloseColumn: OLColumnClose?
    /// The task open in the iPad's task column, on the page beside it: its
    /// row there shows selected, as a list's row does beside the Mac's details card.
    /// Set, it also says the column is open: the page's own buttons in the
    /// window's toolbar (a list's Select and ⋯) stand down while it is, so
    /// the bar over the column holds only Say tasks and the +, and the
    /// column's own ×, star and ⋯ aren't crowded by a second row.
    @Entry var olOpenTaskID: UUID?
    /// The screen's compact bar is up over its top bar: the top bar's way
    /// back and buttons give VoiceOver (and the tests) the bar's instead.
    @Entry var olTopBarCovered = false
}

private struct ScreenIdentifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityElement(children: .contain).accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

// MARK: - C2 Top bar

/// The 44 pt bar at the top of a screen (`.topbar`): a leading item and
/// trailing buttons. Its items pad 10 pt into the gutter, as the design's
/// −10 margin does, so their text lines up with the content below.
///
/// On a page the iPad's sidebar has lit (`OLSidebarTopBar`) the leading
/// item, the way back or a sheet's eyebrow, gives way: to nothing, the
/// sidebar being the way between places, or to the place's serif title in
/// place of a sheet's eyebrow and Done. A bar left with nothing to show
/// takes no room.
/// In the iPad's task column the way back gives way to a × that closes it.
struct OLTopBar<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(\.olSidebarTopBar) private var sidebar
    @Environment(\.olCloseColumn) private var closeColumn
    @Environment(\.olTopBarCovered) private var covered

    init(@ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        if let sidebar, sidebar.closesColumn {
            // The task column's page: × closes the column, as the Mac's
            // details card's does, where the way back would read as going to
            // the page that's still beside it.
            HStack(spacing: 8) {
                OLIconButton("xmark", label: "Close", kind: .bare, iconSize: 20, tint: OL.ink) { closeColumn?() }
                    .accessibilityIdentifier("column.close")
                Spacer(minLength: 0)
                HStack(spacing: 0) { trailing }
            }
            .frame(minHeight: 44)
            .padding(.horizontal, -10)
        } else if let sidebar, let title = sidebar.title {
            HStack(spacing: 8) {
                OLTitle(title)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            // The page under a title of its own starts a header's gap down,
            // as Find's field does under its title.
            .padding(.bottom, OLMetrics.headerGap - 8)
        } else if sidebar != nil {
            if Trailing.self != EmptyView.self {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    trailing
                }
                .frame(minHeight: 44)
                .padding(.horizontal, -10)
            }
        } else {
            HStack(spacing: 8) {
                leading
                Spacer(minLength: 0)
                // Under the compact bar, which carries them, VoiceOver
                // (and a test) finds them there, once.
                HStack(spacing: 0) { trailing }
                    .accessibilityHidden(covered)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, -10)
            .preference(key: OLScreenTrailingKey.self,
                        value: Trailing.self == EmptyView.self ? nil : OLScreenTrailing(view: AnyView(trailing)))
        }
    }
}

/// What closes the iPad's task column, handed to its page's top bar: one
/// action whatever the column shows, so it compares equal to itself and
/// the page needn't redraw for it.
nonisolated struct OLColumnClose: Equatable, Sendable {
    let perform: @MainActor @Sendable () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool { true }

    @MainActor func callAsFunction() { perform() }
}

/// A page shown as the iPad sidebar's place (a list, Find, Settings at the
/// bottom of the detail's stack), for its top bar: the sidebar row lit
/// beside it already says where it is and goes back to the tab's root, so
/// the bar drops its way back; Settings, a sheet on the phone, swaps its
/// eyebrow and Done for `title`. `identifier` is the screen's own, so a
/// sheet presented from the page keeps its bar.
struct OLSidebarTopBar: Hashable {
    let identifier: String
    var title: String?
    /// The page is the iPad's task column's (`PadWorkspace`): its way back
    /// is a × that closes the column (`olCloseColumn`).
    var closesColumn = false
}

extension OLTopBar where Trailing == EmptyView {
    init(@ViewBuilder leading: () -> Leading) {
        self.init(leading: leading, trailing: { EmptyView() })
    }
}

/// The top bar's date or count (`.eyebrow`), in the colour of what it's about.
struct OLEyebrow: View {
    let text: String
    var color: Color = OL.muted

    init(_ text: String, color: Color = OL.muted) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(OLFont.eyebrow)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .contentTransition(.numericText())
    }
}

/// "< Today" (`.back`): the previous screen's title in the accent text,
/// cut short with an ellipsis when it's too long for the bar, so the link
/// still names where it goes rather than a bare "Back"; VoiceOver always
/// hears the whole title.
struct OLBackButton: View {
    let title: String
    let action: () -> Void
    /// The chevron grows with the text beside it.
    @ScaledMetric(relativeTo: .body) private var chevron: CGFloat = 20
    @Environment(\.olTopBarCovered) private var covered

    /// The longest title the bar shows in full beside a screen's own buttons.
    static let longestTitle = 20

    /// `title` as the link shows it: whole, or its first words up to
    /// `longestTitle` characters and an ellipsis.
    static func shown(_ title: String) -> String {
        guard title.count > longestTitle else { return title }
        let cut = title.prefix(longestTitle - 1)
        // At a word's end where there's one to cut at, else mid-word.
        let words = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return words.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) + "…"
    }

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Image(systemName: "chevron.left")
                    .font(.system(size: chevron, weight: .medium))
                    .frame(width: chevron + 2, height: chevron + 2)
                Text(Self.shown(title))
                    .lineLimit(1)
            }
            .font(OLFont.link)
            .foregroundStyle(OL.accentText)
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel("Back to \(title)")
        // Under the compact bar, which offers the same way back.
        .accessibilityHidden(covered)
        .modifier(OLScreenBackMarker(title: title, action: action))
    }
}

// MARK: - C3 Header

/// A screen's serif title and its line under (`.vt`, `.sub`).
struct OLHeader: View {
    let title: String
    var sub: String?
    var subFont: Font
    /// Above the title, 4 pt; the list page uses 14 under its tile.
    var topSpacing: CGFloat = 4

    init(_ title: String, sub: String? = nil, subFont: Font = OLFont.meta, topSpacing: CGFloat = 4) {
        self.title = title
        self.sub = sub
        self.subFont = subFont
        self.topSpacing = topSpacing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            OLTitle(title)
            if let sub {
                Text(sub)
                    .font(subFont)
                    .foregroundStyle(OL.muted)
                    .contentTransition(.numericText())
            }
        }
        .padding(.top, topSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A page's large title: SF Pro bold at 34 pt with −0.025 em tracking, as
/// the design canvas sets "Today" and "Lists" (`OLMetrics.titleSize`); 32 on
/// a list's page beside its ring. Scales the chosen size with Dynamic Type,
/// smaller titles in cards too.
struct OLTitle: View {
    let text: String
    let style: Font.TextStyle
    @ScaledMetric private var size: CGFloat
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(_ text: String, size: CGFloat = OLMetrics.titleSize, style: Font.TextStyle = .largeTitle) {
        self.text = text
        self.style = style
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
    }

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .bold))
            .tracking(-0.025 * size)
            .foregroundStyle(OL.ink)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
            .accessibilityAddTraits(.isHeader)
            .modifier(PageTitle(text: style == .largeTitle ? text : nil))
    }

    private struct PageTitle: ViewModifier {
        let text: String?

        func body(content: Content) -> some View {
            if let text { content.olScreenTitle(text) } else { content }
        }
    }
}

// MARK: - C4 Group header, link rows

/// A titled group of cards (`.group`): 24 pt above, the header, 8 pt, then
/// the content.
struct OLGroup<Accessory: View, Content: View>: View {
    let title: String
    var topSpacing: CGFloat = OLMetrics.groupGap
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    init(_ title: String, topSpacing: CGFloat = OLMetrics.groupGap,
         @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content) {
        self.title = title
        self.topSpacing = topSpacing
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OLGroupHeader(title) { accessory }
            content
        }
        .padding(.top, topSpacing)
    }
}

extension OLGroup where Accessory == EmptyView {
    init(_ title: String, topSpacing: CGFloat = OLMetrics.groupGap, @ViewBuilder content: () -> Content) {
        self.init(title, topSpacing: topSpacing, accessory: { EmptyView() }, content: content)
    }
}

/// `.gh`: 15/20 semibold muted, with an optional trailing action or value.
struct OLGroupHeader<Accessory: View>: View {
    let title: String
    @ViewBuilder var accessory: Accessory

    init(_ title: String, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            accessory
        }
        .font(OLFont.groupHeader)
        .foregroundStyle(OL.muted)
        .frame(minHeight: 20)
        .padding(.horizontal, 4)
    }
}

extension OLGroupHeader where Accessory == EmptyView {
    init(_ title: String) { self.init(title, accessory: { EmptyView() }) }
}

/// A group header's trailing action (`.gh .act`): "3 to plan".
struct OLGroupAction: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        // A 44 pt target that leaves the header its 20 pt line: a button
        // takes taps within its label, so the room is the label's.
        Button(action: action) {
            Text(title)
                .padding(.vertical, 12)
                .contentShape(.rect)
        }
        .font(OLFont.groupHeader.weight(.medium))
        .foregroundStyle(OL.accentText)
        .buttonStyle(OLPressStyle())
        .padding(.vertical, -12)
    }
}

/// A group header that goes somewhere: "2 done today ›", "History ›". The
/// count is a number with a space before its words, as the design sets it.
struct OLLinkRow: View {
    let title: String
    var count: Int?
    var topSpacing: CGFloat = 20
    let action: () -> Void

    init(_ title: String, count: Int? = nil, topSpacing: CGFloat = 20, action: @escaping () -> Void) {
        self.title = title
        self.count = count
        self.topSpacing = topSpacing
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                // The count and its words one line, a word space apart, as a
                // fold's "1 done" is, not set apart ("4  without a date").
                Text(count.map { "\($0) \(title)" } ?? title)
                    .contentTransition(.numericText())
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
            }
            .font(OLFont.groupHeader)
            .foregroundStyle(OL.muted)
            .padding(.horizontal, 4)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(OLPressStyle())
        .padding(.top, topSpacing)
        .accessibilityLabel(count.map { "\($0) \(title)" } ?? title)
    }
}

// MARK: - C37 Fold

/// "1 done ›", which shows the done rows under it when open. The chevron
/// turns a quarter over 160 ms.
struct OLFold<Content: View>: View {
    let title: String
    var count: Int?
    var identifier: String?
    @Binding var isExpanded: Bool
    @ViewBuilder var content: Content
    @Environment(\.olStyle) private var style

    init(_ title: String, count: Int? = nil, identifier: String? = nil, isExpanded: Binding<Bool>,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.count = count
        self.identifier = identifier
        _isExpanded = isExpanded
        self.content = content()
    }

    var body: some View {
        // The card sits right under the 44 pt header, as the design's.
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(style.animation(OLStyle.fold)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(count.map { "\($0) \(title)" } ?? title)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .font(OLFont.groupHeader)
                .foregroundStyle(OL.muted)
                .padding(.horizontal, 4)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(OLPressStyle())
            .accessibilityLabel(count.map { "\($0) \(title)" } ?? title)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityIdentifier(identifier ?? "", isEnabled: identifier != nil)
            if isExpanded { content }
        }
        .padding(.top, 20)
    }
}
