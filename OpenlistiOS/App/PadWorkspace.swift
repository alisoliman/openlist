import SwiftUI
import UIKit

/// A regular-width iPad window as the 2030 canvas draws it (`Pad`): the
/// inset sidebar card down the left on the ground, as the Mac's (`Main`),
/// without its traffic lights; the place on show in the main column beside
/// it, drawn as the phone draws it but at the iPad's measure; and the ink +
/// at the bottom right, which adds a task where you are.
///
/// The main column holds the same route stacks as the phone's dock, so
/// links, restoring and the compact layout land the same. A task opened
/// from a page sits in a column of its own beside it where the main column
/// is wide enough (`PadTaskColumnHost`). Narrower than `leastWidth` (an
/// iPad's Split View at its smaller sizes), the window takes the phone's
/// dock instead (`PhoneShell`).
struct PadWorkspace: View {
    /// The screens' own bottom bars, for the tray to clear.
    let screenBars: OLScreenBars
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @State private var window = CGRect.zero
    /// The hardware keyboard's row on the page on show.
    @State private var keys = PadKeys()

    var body: some View {
        let navigator = env.navigator
        let detailWidth = max(0, window.width - PadLayout.mainLeading)
        ZStack(alignment: .topLeading) {
            // The main column runs from beside the sidebar to the window's
            // edges, under the status bar, its pages keeping to the safe
            // area; clipped there, so pushed pages slide in from the
            // trailing edge and never over the sidebar.
            PadMainColumn(tab: navigator.tab)
                .clipped()
                .padding(.leading, PadLayout.mainLeading)
                .ignoresSafeArea()
            PadSidebar()
                .padding(.leading, PadLayout.margin)
                .padding(.top, PadLayout.sidebarTop)
                .padding(.bottom, PadLayout.margin)
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .overlay(alignment: .bottomTrailing) {
            // At the page's corner: beside a task column, the page the task
            // came from; away while a task's page has the whole column, or
            // Select's bar has its place, as the dock goes on a phone. It
            // stays in the window, out of sight, as Capture's popover hangs
            // from it however Capture was asked for (⌘N, a link).
            PadPlus(isShown: PadPlus.isShown(navigator, selecting: env.selection.isActive))
                .padding(.trailing, PadLayout.plusTrailing
                    + (navigator.showsTaskColumn ? navigator.taskColumnWidth + 1 - PadLayout.margin : 0))
                .padding(.bottom, PadLayout.plusBottom)
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .overlay(alignment: .bottom) {
            // A page's selection: its select bar in the +'s place, over the
            // main column (`PhoneSelect`).
            PadSelectBarHost()
                .padding(.leading, PadLayout.mainLeading)
        }
        .overlay(alignment: .bottom) {
            PadTrayHost(screenBars: screenBars)
                .padding(.leading, PadLayout.mainLeading)
        }
        .background {
            OLGround().ignoresSafeArea()
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { window = $0 }
        }
        // One ground under the sidebar and the pages: theirs draw its lights
        // where the window's are, so the two read as one surface.
        .environment(\.olGroundWindow, window == .zero ? nil : window)
        // The arrow keys, Space, Return and ⌘⌫ on the page's rows.
        .modifier(PadKeysHost(keys: keys))
        // The detail's width decides whether a task's page fits in a
        // column beside the page it came from, and how wide.
        .onChange(of: PadTaskColumnMeasure.width(in: detailWidth - PadLayout.margin), initial: true) { _, width in
            navigator.taskColumnChanged(fits: width != nil, width: width ?? PadTaskColumnMeasure.ideal)
        }
        .animation(style.fading(OLStyle.snappy), value: navigator.showsTaskColumn)
    }
}

/// The `Pad` artboard's measures, in points.
enum PadLayout {
    /// The window's margin round the sidebar card.
    static let margin: CGFloat = 18
    static let sidebarWidth: CGFloat = 280
    /// Between the sidebar and the main column.
    static let gap: CGFloat = 16
    static let sidebarRadius: CGFloat = 28
    /// The sidebar's top under the status bar.
    static let sidebarTop: CGFloat = 6
    /// Where the main column starts: the margin, the sidebar and the gap.
    static var mainLeading: CGFloat { margin + sidebarWidth + gap }
    /// The main column's top, past the status bar: its ⋯ sits 22 pt below
    /// the sidebar's top, as drawn.
    static let mainTop: CGFloat = 20
    /// The page's gutters in the main column: its words 30 pt in from the
    /// column's edges (`OLMetrics.contentInset` inside these), the column
    /// ending the window's margin before the window does.
    static let pageLeading: CGFloat = 26
    static var pageTrailing: CGFloat { margin + 26 }
    /// The widest a page's column runs, its gutters included.
    static let paperWidth: CGFloat = 1080
    /// The + at the bottom right: 30 pt in from the main column's corner.
    static var plusTrailing: CGFloat { margin + 30 }
    static var plusBottom: CGFloat { margin + 28 }
    static let plusSize: CGFloat = 60
    /// The least window that keeps the sidebar: a phone's measure beside it.
    static var leastWidth: CGFloat { mainLeading + 390 + margin }
    /// A page's select bar: the phone's, its glass no wider than this, its
    /// foot level with the +'s.
    static let selectBarWidth: CGFloat = 480
    static var selectBarBottom: CGFloat { plusBottom }

    /// Where the tray sits over the main column, from its trailing edge and
    /// the window's foot: 12 pt above a page's select bar, centred over the
    /// page as the bar is; 12 pt above Task detail's own bar
    /// (`screenBar`, its lift); else level with the +, clear of it. Beside a
    /// task column (`column`, its width), over the page beside it.
    static func trayPlace(selectBar: Bool, screenBar: CGFloat?, column: CGFloat?) -> (trailing: CGFloat, bottom: CGFloat) {
        let beside = column.map { $0 + 1 } ?? 0
        if selectBar { return (beside, selectBarBottom + OLMetrics.dockHeight + 12) }
        return (beside - (column == nil ? 0 : margin) + plusTrailing + plusSize, screenBar ?? plusBottom - 4)
    }
}

// MARK: - Main column

/// The main column: the place's stack, and beside its top page, where the
/// column is wide enough, the task opened from it (`PhoneNavigator.taskColumn`),
/// as the Mac's details card sits beside its list, with the task's row lit in
/// the list (`olOpenTaskID`).
private struct PadMainColumn: View {
    let tab: PhoneTab
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let environment = env
        PhoneTabStack(tab: tab, env: environment)
            .id(tab)
            .environment(\.showsWorkspaceToolbar, true)
            .environment(\.olScrollToTop, environment.navigator.scrollToTopRequests(for: tab))
            // The last rows scroll clear of the +.
            .environment(\.olPadPlusRoom, PadLayout.plusSize + PadLayout.plusBottom - PadLayout.margin)
    }
}

/// The tray over the main column, placed from what's on show as it changes:
/// beside a task column, over the page the task came from; 12 pt above a
/// page's select bar, centred over it as the + is away, or clear of Task
/// detail's own bar by 12 pt; else level with the +, clear of it.
private struct PadTrayHost: View {
    let screenBars: OLScreenBars
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @State private var isKeyboardUp = false

    var body: some View {
        let navigator = env.navigator
        let column = navigator.showsTaskColumn
        let selectBar = env.selection.isActive && !isKeyboardUp
        let screenBar = !column && navigator.showsScreenBar && !isKeyboardUp
        let place = PadLayout.trayPlace(selectBar: selectBar, screenBar: screenBar ? screenBars.trayLift : nil,
                                        column: column ? navigator.taskColumnWidth : nil)
        TrayHost(announces: navigator.sheet == nil && navigator.cover == nil && navigator.dateSheet == nil
                 && navigator.search == nil && !navigator.hasPageDateSheet)
            .frame(maxWidth: OLMetrics.paperWidth)
            .frame(maxWidth: .infinity)
            .padding(.trailing, place.trailing)
            .padding(.bottom, place.bottom)
            .ignoresSafeArea(.container, edges: .bottom)
            .animation(style.fading(OLStyle.smooth), value: selectBar)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                isKeyboardUp = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                isKeyboardUp = false
            }
    }
}

/// A page's select bar (`PhoneSelect`) in the +'s place: over the main
/// column, beside a task column the page the task came from, level with
/// where the + sits. It rises from below as the + shrinks away, or with
/// Reduce Motion the two cross-fade. Out of sight under the keyboard (its
/// list picker's search), but kept, so the picker it shows stays up.
private struct PadSelectBarHost: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @State private var isKeyboardUp = false

    var body: some View {
        let navigator = env.navigator
        let selecting = env.selection.isActive
        ZStack {
            if selecting {
                PhoneSelectBar()
                    .frame(maxWidth: PadLayout.selectBarWidth)
                    .opacity(isKeyboardUp ? 0 : 1)
                    .allowsHitTesting(!isKeyboardUp)
                    .accessibilityHidden(isKeyboardUp)
                    .transition(style.reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.trailing, navigator.showsTaskColumn ? navigator.taskColumnWidth + 1 : 0)
        .padding(.bottom, PadLayout.selectBarBottom)
        .ignoresSafeArea(.container, edges: .bottom)
        .animation(style.fading(OLStyle.smooth), value: selecting)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isKeyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardUp = false
        }
    }
}

// MARK: - The +

/// The ink + at the main column's bottom right (`Pad`'s "New task"): a tap
/// opens New task for the place on show, in a popover that grows from the
/// +; held, it listens. It presses to 0.96 as the dock's does, and lifts
/// under the pointer.
struct PadPlus: View {
    let isShown: Bool
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style
    @State private var pressed = false

    /// On show beside a task column or wherever the dock would be, and not
    /// while a page selects, whose select bar has its place.
    static func isShown(_ navigator: PhoneNavigator, selecting: Bool) -> Bool {
        (navigator.showsTaskColumn || navigator.showsDock) && !selecting
    }

    var body: some View {
        let navigator = env.navigator
        // Its place stays in the window, Capture's popover hanging from it,
        // with the + in it only while it's on show: away, nothing of it is
        // left to touch, Tab to or hear.
        ZStack {
            Color.clear
                .frame(width: PadLayout.plusSize, height: PadLayout.plusSize)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if isShown {
                plus(navigator)
                    .transition(style.reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(style.fading(OLStyle.smooth), value: isShown)
        .modifier(PadCapturePopover())
    }

    private func plus(_ navigator: PhoneNavigator) -> some View {
        ZStack {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(OL.onAccent)
                .accessibilityHidden(true)
            OLCaptureButton(label: captureLabel, isPressed: $pressed, sayTasks: {
                var request = navigator.captureRequest
                request.listens = true
                navigator.open(.capture(request))
            }, typeTask: {
                navigator.open(.capture(navigator.captureRequest))
            })
            .accessibilityIdentifier("pad.capture")
        }
        .frame(width: PadLayout.plusSize, height: PadLayout.plusSize)
        .background { Circle().fill(OL.accent).olShadow(.fab) }
        .contentShape(.hoverEffect, .circle)
        .hoverEffect(.lift)
        .scaleEffect(pressed && !style.reduceMotion ? OLStyle.pressScale : 1)
        .opacity(pressed ? 0.9 : 1)
        .animation(style.animation(OLStyle.press), value: pressed)
    }

    private var captureLabel: String {
        guard let listID = env.navigator.captureRequest.listID, let list = env.store.list(id: listID),
              !list.isEffectivelyArchived else { return "New task" }
        return "New task in \(list.displayTitle)"
    }
}

/// Capture in a popover from the +: the navigator's Capture sheet, which the
/// shell's own sheet leaves to this beside the sidebar. Dismissing it is
/// Capture's own (Cancel, or a tap outside that asks first when there's a
/// draft), as its sheet's is.
private struct PadCapturePopover: ViewModifier {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style

    /// The capture form's measure: its field and two rows of list chips.
    static let width: CGFloat = 480

    func body(content: Content) -> some View {
        let navigator = env.navigator
        content.popover(item: Binding(get: { request(navigator) }, set: { if $0 == nil { navigator.dismissSheet() } }),
                        attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) { request in
            CaptureScreen(request: request, draft: navigator.captureDraft, spoken: navigator.capturedSpoken)
                .frame(width: Self.width)
                .olSheet(grabber: false)
                .environment(env)
                .environment(\.phoneLibrary, library)
                .environment(\.olStyle, style)
                .environment(\.appClock, env.clock)
                .environment(\.olGroundWindow, nil)
                // As the shell's sheet and cover: Reduce motion stills symbols.
                .symbolEffectsRemoved(style.reduceMotion)
        }
    }

    /// Capture while the navigator has the sidebar's layout; its sheet's
    /// otherwise, which the shell presents.
    private func request(_ navigator: PhoneNavigator) -> CaptureRequest? {
        guard navigator.usesSidebar, case let .capture(request) = navigator.sheet else { return nil }
        return request
    }
}

// MARK: - The task column

/// A page of the workspace's stack, with the task opened from it in a
/// column of its own beside it while it's the page on top, its row lit
/// (`olOpenTaskID`), as the Mac's details card sits beside its list.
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
            .animation(style.fading(OLStyle.smooth), value: column.first)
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
            .environment(\.olPadPages, [])
            .background(OLGround().ignoresSafeArea())
            // The page's poster bleeds sideways to the screen's edges on a
            // phone; here the column's edges hold it, and only them.
            .clipShape(SideEdges())
    }

    /// The column's sides, open above and below, so the poster still runs up
    /// behind the status bar.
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

// MARK: - Environment

extension EnvironmentValues {
    /// The page is in the iPad's workspace, beside its sidebar: the sidebar
    /// is the way between places, and Capture a popover from the +.
    @Entry var showsWorkspaceToolbar = false
    /// The screens (by `screenIdentifier`) the iPad's main column shows
    /// itself, which take its measure: the `Pad` artboard's gutters, its
    /// 40 pt title and larger rows. Not a sheet's screen presented from
    /// one of them.
    @Entry var olPadPages: Set<String> = []
    /// Set by `OLScreen` on a page in the iPad's main column, for the parts
    /// drawn at the iPad's measure (`OLPageTitle`, Up next, rows).
    @Entry var olPadMetrics = false
    /// The window's frame, in global coordinates, where a page's ground
    /// draws the window's lights rather than its own (`OLGround`).
    @Entry var olGroundWindow: CGRect?
    /// Room under a main column page's last row for the + over it.
    @Entry var olPadPlusRoom: CGFloat = 0
}
