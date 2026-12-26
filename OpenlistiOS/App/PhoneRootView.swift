//
//  PhoneRootView.swift
//  OpenlistiOS
//

import CoreSpotlight
import SwiftData
import SwiftUI
import UIKit
import WidgetKit

/// The shell over the live library. The dock and iPad sidebar share the
/// scene's navigation, sheets and covers (`PhoneNavigator.Place`).
struct PhoneRootView: View {
    var body: some View {
        PhoneLibraryHost { PhoneShell() }
    }
}

private struct PhoneShell: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion
    @Environment(\.undoManager) private var undoManager
    @Environment(\.horizontalSizeClass) private var widthClass
    @State private var bottomSafeArea: CGFloat = 34
    /// Task detail's and Select's own bars, as tall as their words make them.
    @State private var screenBars = OLScreenBars()
    /// The keyboard is up: the dock goes behind it, as a tab bar does,
    /// rather than riding above it and taking the rows' room.
    @State private var isKeyboardUp = false
    /// Where the phone was, for the system to put back if it ends the app in
    /// the background.
    @SceneStorage("phone.place") private var savedPlace: Data?
    /// The window's width, for the sidebar's least (`PadLayout.leastWidth`);
    /// nil until measured.
    @State private var windowWidth: CGFloat?
    /// Focus zooms from the ▶ that opened it (`olFocusSource`).
    @Namespace private var focusZoom

    var body: some View {
        @Bindable var navigator = env.navigator
        overlays(Group {
            if !isLaidOut {
                // A regular window's layout waits for its width, so a narrow
                // Split View never builds the sidebar first.
                OLGround().ignoresSafeArea()
            } else if usesSidebar {
                PadWorkspace(screenBars: screenBars)
            } else {
                dockWorkspace
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { windowWidth = $0 })
        .environment(screenBars)
        .overlay(alignment: .top) {
            if env.chatGPT.banner != nil, navigator.sheet == nil, navigator.cover == nil {
                HandoffBanner(connection: env.chatGPT) { navigator.show(.handoffs) }
            }
        }
        .overlay(alignment: .top) { PhoneNoticeBanner() }
        .background { KeyboardShortcuts() }
        // The app icon's badge, and Spotlight's results opening their task.
        .background { PhoneBadgeKeeper() }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let id = PhoneSpotlight.taskID(in: activity) { env.navigator.show(.taskDetail(id)) }
        }
        .background {
            // The home indicator's inset, never the keyboard's.
            GeometryReader { proxy in
                Color.clear.onAppear { bottomSafeArea = proxy.safeAreaInsets.bottom }
                    .onChange(of: proxy.safeAreaInsets.bottom) { _, value in bottomSafeArea = value }
            }
            .ignoresSafeArea(.keyboard)
        }
        .onChange(of: env.selection.isActive) { _, active in
            if active { PadWindowState.keyWindow?.endEditing(true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isKeyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardUp = false
        }
        // Capture and Settings are sheets: a task to finish, and options to
        // set, over the screen they came from. Settings has its own stack and
        // keeps every change as it's made, so a swipe down loses nothing.
        // Beside the iPad's sidebar, Capture is a popover from the + instead
        // (`PadWorkspace`).
        .sheet(item: rootSheet) { sheet in
            PhoneSheetContent(sheet: sheet)
                .environment(env)
                .environment(\.phoneLibrary, library)
                .environment(\.olStyle, style)
                .environment(\.appClock, env.clock)
                .symbolEffectsRemoved(style.reduceMotion)
        }
        .fullScreenCover(item: rootCover) { cover in
            PhoneCoverContent(cover: cover)
                .environment(\.olFocusZoom, OLFocusZoom(namespace: focusZoom))
                .environment(env)
                .environment(\.phoneLibrary, library)
                .environment(\.olStyle, style)
                .environment(\.appClock, env.clock)
                .symbolEffectsRemoved(style.reduceMotion)
        }
        // The date sheet (`PhoneSwipeDate`), over the dimmed page.
        .sheet(item: $navigator.dateSheet) { request in
            PhoneDateSheet(request: request)
                .environment(env)
                .environment(\.phoneLibrary, library)
                .environment(\.olStyle, style)
                .environment(\.appClock, env.clock)
                .symbolEffectsRemoved(style.reduceMotion)
        }
        // Voice (`PhoneVoice`), from holding the +.
        .fullScreenCover(item: $navigator.voice, onDismiss: navigator.voiceDismissed) { request in
            VoiceCaptureScreen(request: request, finished: { _ in navigator.voice = nil }, typeInstead: {
                // New task for the same place, once Voice has gone.
                var typed = request
                typed.listens = false
                navigator.open(.capture(typed))
            }, microphoneOff: {
                // Turned down as it asked: "Openlist can't hear you" instead.
                navigator.micOffAfterVoice = request
                navigator.voice = nil
            })
                .environment(env)
                .environment(\.phoneLibrary, library)
                .environment(\.olStyle, style)
                .environment(\.appClock, env.clock)
                .symbolEffectsRemoved(style.reduceMotion)
        }
        // The microphone off and a sync conflict (MacStates).
        .modifier(PhoneStatesPresenter())
        // The lifted row's Move to list….
        .sheet(item: Binding(get: { navigator.liftMovesTaskID.flatMap { env.store.block(id: $0) } },
                             set: { if $0 == nil { navigator.liftMovesTaskID = nil } })) { task in
            ListPickerSheet(title: "Move to", excluding: Set([task.listID].compactMap(\.self)),
                            suggested: library.suggestedDestination(for: task)) { list in
                env.actions.move([task], to: list)
            }
            .environment(env)
            .environment(\.phoneLibrary, library)
            .environment(\.olStyle, style)
            .symbolEffectsRemoved(style.reduceMotion)
        }
        #if DEBUG
        .modifier(ComponentGalleryPresenter())
        #endif
        .environment(\.phoneSelection, env.selection)
        // A repeating task moved to another day asks how (`PhoneRepeatMove`),
        // in the app's style: inside the environment that carries it.
        // Never over the date sheet or Voice, which present from here too;
        // the date sheet makes its change once it has gone.
        .modifier(RepeatMovePresenter(isActive: env.navigator.sheet == nil && env.navigator.cover == nil
                                          && env.navigator.dateSheet == nil && env.navigator.voice == nil))
        .environment(\.olStyle, style)
        .environment(\.olFocusZoom, OLFocusZoom(namespace: focusZoom))
        // Symbols' bounces and morphs go with the in-app Reduce motion as
        // they do with the system's.
        .symbolEffectsRemoved(style.reduceMotion)
        .environment(\.appClock, env.clock)
        .environment(\.calendar, env.settings.calendar)
        .environment(\.olDockDrop, dockDrop)
        .tint(OL.accent)
        .preferredColorScheme(env.settings.appearance.colorScheme)
        .onChange(of: env.settings.appearance, initial: true) { _, appearance in
            if ReviewSession.identifier == nil, MobileAppearance.publish(appearance.rawValue) {
                WidgetCenter.shared.reloadAllTimelines()
            }
            env.appearanceChanged()
        }
        .onAppear {
            Self.followSystemMotionAndHaptics(env.settings)
            env.actions.sceneUndoManager = undoManager
            if let migrated = env.windowAppeared(restoring: savedPlace) { savedPlace = migrated }
            if isLaidOut { navigator.layoutChanged(usesSidebar: usesSidebar) }
        }
        // Once the layout is known, and as it changes.
        .onChange(of: isLaidOut ? usesSidebar : nil) { _, sidebar in
            if let sidebar { navigator.layoutChanged(usesSidebar: sidebar) }
        }
        // Going anywhere else ends a page's selection.
        .onChange(of: navigator.visibleRoute) { env.selection.end() }
        .onChange(of: navigator.tab) { env.selection.end() }
        .onChange(of: navigator.search != nil) { _, searching in if searching { env.selection.end() } }
        .onChange(of: undoManager) { _, manager in env.actions.sceneUndoManager = manager }
        .onChange(of: navigator.place) { _, place in savedPlace = env.savedPlace(place) }
    }

    /// The navigator's sheet, but for Capture beside the sidebar, which is a
    /// popover from the + there. By the navigator's layout, which hands
    /// Capture from one to the other once the first has closed.
    private var rootSheet: Binding<PhoneSheet?> {
        let navigator = env.navigator
        let isLaidOut = isLaidOut
        return Binding(get: {
            guard isLaidOut else { return nil }
            if navigator.usesSidebar, case .capture = navigator.sheet { return nil }
            return navigator.sheet
        }, set: { navigator.sheet = $0 })
    }

    /// The navigator's cover, but for Triage beside the sidebar, which is
    /// the Inbox's page there; until the navigator has moved it, nothing.
    private var rootCover: Binding<PhoneCover?> {
        let navigator = env.navigator
        let usesSidebar = usesSidebar
        let isLaidOut = isLaidOut
        return Binding(get: {
            guard isLaidOut else { return nil }
            return usesSidebar && navigator.cover == .triage && navigator.coverPath.isEmpty ? nil : navigator.cover
        }, set: { navigator.cover = $0 })
    }

    /// The sidebar whenever the window is regular width and holds a phone's
    /// measure beside it, whatever the device: the layout follows the space
    /// it has (Layout › Size classes: "Determine layout based on size
    /// classes, not device type or orientation"), so a wide iPad window in
    /// either orientation and an iPad's Split View at its larger size get
    /// it, and Slide Over and a narrow Split View the dock.
    private var usesSidebar: Bool {
        widthClass == .regular && (windowWidth ?? .infinity) >= PadLayout.leastWidth
    }

    /// The layout is known: compact, or a regular window measured.
    private var isLaidOut: Bool {
        widthClass != .regular || windowWidth != nil
    }

    private var dockWorkspace: some View {
        let environment = env
        @Bindable var navigator = environment.navigator
        let selecting = environment.selection.isActive
        let searching = navigator.search != nil
        let showsDock = navigator.showsDock && !isKeyboardUp && !selecting && !searching
        return TabView(selection: $navigator.tab) {
            ForEach(PhoneTab.allCases) { tab in
                Tab(tab.title, systemImage: tab.symbol, value: tab) {
                    PhoneTabStack(tab: tab, env: environment)
                        .toolbarVisibility(.hidden, for: .tabBar)
                        // The inset below doesn't pass through to the tab's scroll view.
                        // The select bar takes the dock's room, so the
                        // selection's hint ends above it.
                        .environment(\.olDockRoom, showsDock || selecting
                                     ? OLMetrics.dockHeight - dockDrop : 0)
                        .environment(\.olScrollToTop, navigator.scrollToTopRequests(for: tab))
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ZStack {
                // Under Reduce Motion they cross-fade in place.
                let rises: AnyTransition = style.reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
                if showsDock {
                    DockHost()
                        .transition(rises)
                } else if selecting {
                    PhoneSelectBar()
                        .transition(rises)
                }
            }
            // Let the dock sit 28 pt above the screen's edge.
            .offset(y: dockDrop)
        }
        .animation(style.fading(OLStyle.smooth), value: showsDock)
        .animation(style.fading(OLStyle.smooth), value: selecting)
        .overlay(alignment: .bottom) {
            TrayHost(announces: navigator.sheet == nil && navigator.cover == nil && navigator.dateSheet == nil
                     && navigator.search == nil && !navigator.hasPageDateSheet)
                .padding(.bottom, trayLift(showsDock: showsDock || selecting,
                                           screenBar: navigator.showsScreenBar && !isKeyboardUp))
        }
        // The dragged + over everything, following the finger
        // (`PhoneMagicPlus`); let go elsewhere, it springs home.
        .overlay {
            if let location = environment.plusDrag.location {
                OLFloatingPlus(returning: environment.plusDrag.isReturning)
                    .position(location)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .animation(environment.plusDrag.isReturning ? style.fading(OLStyle.bouncy) : nil, value: location)
            }
        }
        .animation(style.fading(OLStyle.smooth), value: searching)
    }

    /// What floats over either layout: a held row lifted over the dimmed,
    /// blurred page with its menu (`PhoneLongPress`), search pulled down
    /// over the page (`PhoneSearch`), and First launch (`PhoneWelcome`).
    private func overlays(_ content: some View) -> some View {
        let navigator = env.navigator
        // The page clears as the lifted row is put down, with its card.
        let lifted = navigator.lift.map { !$0.isLeaving } ?? false
        return content
            .blur(radius: lifted && !style.reduceMotion ? 3 : 0)
            .overlay {
                if lifted {
                    ZStack {
                        OL.ground.opacity(0.55)
                        OL.Tint.scrim.color.opacity(0.5)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .overlay {
                if let lift = navigator.lift {
                    GeometryReader { proxy in
                        PhoneLiftOverlay(lift: lift, size: proxy.size)
                    }
                    .ignoresSafeArea()
                    .transition(.opacity)
                }
            }
            .overlay {
                if let search = navigator.search {
                    SearchScreen(request: search)
                        .id(search.id)
                        .transition(.opacity)
                }
            }
            // Under First launch, nothing but it for VoiceOver.
            .accessibilityHidden(env.showsWelcome)
            // First launch over everything; Start hands over to Today as it
            // fades and opens out (`PhoneWelcome`).
            .overlay {
                if env.showsWelcome {
                    PhoneWelcome { withAnimation(style.fading(OLStyle.smooth)) { env.finishWelcome() } }
                        .accessibilityAddTraits(.isModal)
                        .transition(style.reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.04)))
                }
            }
            .animation(style.fading(OLStyle.snappy), value: lifted)
            .animation(style.fading(OLStyle.smooth), value: navigator.search != nil)
    }

    /// Settings no longer has its own Reduce motion and Haptics, which only
    /// mirrored the system's (`PhoneSettings`): the system's apply. A value
    /// an older version saved is put back to the default, so nothing stays
    /// off with no way to turn it on; a launch argument (review recordings,
    /// tests) still sets them for the run.
    static func followSystemMotionAndHaptics(_ settings: AppSettings) {
        let launched = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        if launched["settings.reducesMotion"] == nil, settings.reducesMotion { settings.reducesMotion = false }
        if launched["settings.haptics"] == nil, !settings.playsHaptics { settings.playsHaptics = true }
    }

    private var style: OLStyle {
        OLStyle(reduceMotion: env.settings.reducesMotion || systemReducesMotion,
                haptics: env.settings.playsHaptics,
                dwell: Double(min(8, max(2, env.settings.undoDwellSeconds))))
    }

    /// Negative on phones without a home indicator: lift the dock to keep
    /// the same 28-point gap above the physical screen edge on every phone.
    private var dockDrop: CGFloat { usesSidebar ? 0 : bottomSafeArea - OLMetrics.dockBottom }

    /// 12 pt above the dock, or above a screen's own bottom bar, else 32 pt
    /// above the screen's edge.
    private func trayLift(showsDock: Bool, screenBar: Bool) -> CGFloat {
        if showsDock { return OLMetrics.dockHeight + 12 - dockDrop }
        if screenBar { return screenBars.trayLift - dockDrop }
        return max(0, 32 - bottomSafeArea)
    }
}

/// A tab's navigation stack. Every pushed route can land on any tab.
struct PhoneTabStack: View {
    let tab: PhoneTab
    let env: PhoneEnvironment
    @Environment(\.showsWorkspaceToolbar) private var showsWorkspaceToolbar

    var body: some View {
        let navigator = env.navigator
        // Less the iPad's task column, which sits beside the stack's top
        // page (`PadTaskColumnHost`).
        NavigationStack(path: Binding(get: { navigator.mainPath(for: tab) },
                                      set: { navigator.setMainPath($0, for: tab) })) {
            page(root, route: nil)
                .navigationDestination(for: PhoneRoute.self) { route in
                    page(PhoneScreen(route: route), route: route)
                }
        }
        // The column coming or going without the pages changing (the
        // window widening at launch, a rotation) sets the stack afresh: a
        // stack reads its pages again only when they change.
        .id(navigator.taskColumnFits)
    }

    /// `route` nil for the tab's root.
    private func page(_ content: some View, route: PhoneRoute?) -> some View {
        let path = env.navigator.path(for: tab)
        return content
            .environment(env)
            .environment(\.showsWorkspaceToolbar, showsWorkspaceToolbar)
            .environment(\.olSidebarTopBar, sidebarTopBar(for: route, in: path))
            // Beside the iPad's sidebar, the page takes the main column's
            // measure (`PadLayout`); a sheet's screen from it doesn't.
            .environment(\.olPadPages, showsWorkspaceToolbar ? Self.padPages(route ?? env.navigator.root(of: tab)) : [])
            // Beside the iPad's sidebar, the task opened from the page on
            // top sits in a column beside it (`PadTaskColumnHost`), its row lit.
            .modifier(PadTaskColumnHost(tab: tab, page: route, isWorkspace: showsWorkspaceToolbar))
    }

    /// A list or Search at the bottom of a stack beside the sidebar is the
    /// sidebar's place on show, lit there: its page drops the way back to
    /// the tab's root, which is a sidebar row too.
    private func sidebarTopBar(for route: PhoneRoute?, in path: [PhoneRoute]) -> OLSidebarTopBar? {
        guard showsWorkspaceToolbar, let route, path.first == route else { return nil }
        switch route {
        case .list, .find: return OLSidebarTopBar(identifier: route.screenIdentifier)
        default: return nil
        }
    }

    @ViewBuilder private var root: some View {
        switch tab {
        case .today: TodayScreen()
        case .inbox: InboxScreen()
        case .upcoming: UpcomingScreen()
        case .lists: ListsScreen()
        case .calendar: calendar
        }
    }

    /// The screens `route`'s page shows: Calendar's root holds both depths.
    static func padPages(_ route: PhoneRoute) -> Set<String> {
        switch route {
        case .calendar, .timeline: [PhoneRoute.calendar.screenIdentifier, PhoneRoute.timeline.screenIdentifier]
        default: [route.screenIdentifier]
        }
    }

    /// Calendar's seven days, or a day's hours pinched in from them
    /// (`CalendarZoom`).
    private var calendar: some View {
        CalendarZoom(navigator: env.navigator)
    }
}

/// The screen for a route, wherever it's shown.
struct PhoneScreen: View {
    let route: PhoneRoute

    var body: some View {
        switch route {
        case .today: TodayScreen()
        case .calendar: CalendarScreen()
        case .timeline: TimelineScreen()
        case .activity: ActivityScreen()
        case .handoffs: HandoffsScreen()
        case .upcoming: UpcomingScreen()
        case let .taskDetail(id): TaskDetailScreen(taskID: id)
        case let .taskHistory(id): TaskHistoryScreen(taskID: id)
        case .inbox: InboxScreen()
        case .triage: FilingScreen()
        case .lists: ListsScreen()
        case let .list(id): ListPageScreen(listID: id)
        case let .find(query): FindScreen(query: query)
        case .settings: SettingsScreen()
        case .trash: TrashScreen()
        case .planHours: PlanHoursScreen()
        case let .settingsPage(page): SettingsPageScreen(page: page)
        case .working: FocusScreen()
        case let .capture(request): CaptureScreen(request: request)
        }
    }
}

private struct PhoneSheetContent: View {
    let sheet: PhoneSheet
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        switch sheet {
        case .settings:
            @Bindable var navigator = env.navigator
            NavigationStack(path: $navigator.settingsPath) {
                SettingsScreen()
                    .navigationDestination(for: PhoneRoute.self) { PhoneScreen(route: $0) }
            }
            // Quiet under a page's own date sheet, which announces its toast.
            .overlay(alignment: .bottom) { TrayHost(announces: !env.navigator.hasPageDateSheet).padding(.bottom, 0) }
            .overlay(alignment: .top) {
            if env.chatGPT.banner != nil, navigator.sheet == nil, navigator.cover == nil {
                HandoffBanner(connection: env.chatGPT) { navigator.show(.handoffs) }
            }
        }
        .overlay(alignment: .top) { PhoneNoticeBanner() }
            .modifier(RepeatMovePresenter(isActive: true))
            // One height, so no grabber, which would say it resizes.
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
        case let .capture(request):
            // Sized to its content, which only it changes: no grabber.
            CaptureScreen(request: request, draft: env.navigator.captureDraft,
                          spoken: env.navigator.capturedSpoken)
                .olSheet(grabber: false)
        }
    }
}

/// A cover's screen, with its own stack: a task opened from Working pushes
/// over the timer, and Back comes back to it.
private struct PhoneCoverContent: View {
    let cover: PhoneCover
    @Environment(PhoneEnvironment.self) private var env
    @State private var screenBars = OLScreenBars()

    var body: some View {
        @Bindable var navigator = env.navigator
        NavigationStack(path: $navigator.coverPath) {
            Group {
                switch cover {
                case .working: FocusScreen()
                case .triage: FilingScreen()
                }
            }
            .navigationDestination(for: PhoneRoute.self) { PhoneScreen(route: $0) }
        }
        .environment(screenBars)
        .modifier(FocusZoomTransition(isFocus: cover == .working))
        .modifier(RepeatMovePresenter(isActive: true))
        // Above the screen's own bar however tall its words have made it,
        // and no wider than the page's measure on an iPad.
        // Quiet under a page's own date sheet (Filing's), which announces.
        .overlay(alignment: .bottom) {
            TrayHost(announces: !env.navigator.hasPageDateSheet)
                .frame(maxWidth: OLMetrics.paperWidth)
                .padding(.bottom, screenBars.trayLift)
        }
        .overlay(alignment: .top) {
            if env.chatGPT.banner != nil, navigator.sheet == nil, navigator.cover == nil {
                HandoffBanner(connection: env.chatGPT) { navigator.show(.handoffs) }
            }
        }
        .overlay(alignment: .top) { PhoneNoticeBanner() }
    }
}

/// Focus zooming from the ▶ that opened it, when one did
/// (`PhoneNavigator.focusSource`); else the cover's own rise.
private struct FocusZoomTransition: ViewModifier {
    let isFocus: Bool
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olFocusZoom) private var zoom

    func body(content: Content) -> some View {
        Group {
            if isFocus, let zoom, let source = env.navigator.focusSource {
                content.navigationTransition(.zoom(sourceID: source, in: zoom.namespace))
            } else {
                content
            }
        }
        // Opened next from a link or a notification, it rises as a cover does.
        .onDisappear { if isFocus { env.navigator.focusSource = nil } }
    }
}

/// The screens' own bottom bars (`OLActionDock`) on show in a stack, as they
/// report their heights, for the tray to clear the tallest.
@Observable
@MainActor
final class OLScreenBars {
    private var heights: [UUID: CGFloat] = [:]

    func report(_ id: UUID, _ height: CGFloat?) {
        if heights[id] != height { heights[id] = height }
    }

    /// 12 pt above the tallest bar, and never lower than a 64 pt bar asks.
    var trayLift: CGFloat {
        max(OLMetrics.trayAboveScreenBar, (heights.values.max() ?? 0) + 12)
    }
}

/// A hardware keyboard's way round: ⌘1–⌘5 as on the Mac, ⌘N for a new task,
/// ⌘F or ⌘K for Find and ⌘, for Settings, as the dock and Lists offer them. They
/// stand down while a sheet or cover is up, whose own keys (Esc, ⌘↩) work,
/// and while a mode such as Select has the dock's place. On iPad the menu
/// bar lists them and answers their keys (`PhoneCommands`), but for ⌘,,
/// which the system's own Settings item keeps; the iPhone, which shows no
/// menu bar, answers them all with the hidden buttons here, as it did.
private struct KeyboardShortcuts: View {
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let navigator = env.navigator
        // As chosen, not only as last drawn: a page's own sheet, an alert or
        // a menu over the window keeps them from acting under it.
        let free = { !PadWindowState.isCovered(PadWindowState.keyWindow) }
        let shortcuts = PhoneShortcuts(
            isAvailable: navigator.sheet == nil && navigator.cover == nil
                && !navigator.windowIsCovered && !navigator.layerIsUp && !env.selection.isActive,
            newTask: { if free() { navigator.open(.capture(navigator.captureRequest)) } },
            // Search, or beside the sidebar its Find page (`openSearch`).
            find: { if free() { navigator.openSearch() } },
            select: { if free() { navigator.selectPlace($0) } },
            settings: { if free() { navigator.open(.settings) } })
        ZStack {
            // An alias without a second Find item in the iPad menu.
            Button("Find", action: shortcuts.find)
                .keyboardShortcut("k")
            if !PhoneCommands.usesMenuBar {
                ForEach(PhoneShortcuts.places, id: \.key) { place in
                    Button(place.title) { shortcuts.select(place.route) }
                        .keyboardShortcut(KeyEquivalent(place.key))
                }
                Button("New task", action: shortcuts.newTask)
                    .keyboardShortcut("n")
                Button("Find", action: shortcuts.find)
                    .keyboardShortcut("f")
                Button("Settings", action: shortcuts.settings)
                    .keyboardShortcut(",")
            }
        }
        .disabled(!shortcuts.isAvailable)
        .opacity(0)
        .allowsHitTesting(false)
        // Keys only: VoiceOver reaches all of these on screen already.
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(true)
        .focusedSceneValue(\.phoneShortcuts, shortcuts)
    }
}

/// The dock, with Today's progress for its ring, and the list the +
/// captures into.
private struct DockHost: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        let navigator = env.navigator
        let progress = TodayAgenda(tasks: library.tasks, closing: env.actions.closing, now: env.now,
                                   calendar: env.settings.calendar).progress
        OLDock(tab: Binding(get: { navigator.tab }, set: { navigator.select($0) }),
               todayProgress: progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0,
               captureLabel: captureLabel,
               reselect: { navigator.select($0) },
               captureByVoice: { navigator.openVoice(navigator.captureRequest) },
               holdToday: { navigator.show(.activity) },
               capture: { navigator.open(.capture(navigator.captureRequest)) },
               plus: OLDockPlus(lifted: env.plusDrag.isLifted, dragging: env.plusDrag.isDragging,
                                inboxTargeted: env.plusDrag.target == .inbox,
                                handlers: dragHandlers,
                                actions: plusActions,
                                reportHome: { env.plusDrag.home = $0 },
                                reportInbox: { env.plusDrag.inboxZone = $0 }))
    }

    /// What dragging the + does, as VoiceOver actions: a task for the
    /// Inbox, and on a list's page, a heading at its end.
    private var plusActions: [OLPlusAction] {
        let navigator = env.navigator
        return PhonePlusDrag.spokenActions(on: navigator.visibleRoute, inboxListID: navigator.inboxListID).map { action in
            OLPlusAction(name: action.name) { navigator.open(.capture(action.request)) }
        }
    }

    /// The + held and dragged (`PhoneMagicPlus`).
    private var dragHandlers: OLPlusDragHandlers {
        let drag = env.plusDrag
        let haptics = env.haptics
        return OLPlusDragHandlers(lifted: {
            drag.lift()
            haptics.play(.rigid)
        }, moved: { point in
            move(to: point)
        }, dropped: { point in
            move(to: point)
            guard let target = drag.drop() else { return }
            haptics.play(.soft)
            env.navigator.open(.capture(request(for: target)))
        }, settled: {
            drag.settle()
        })
    }

    /// The dragged + over the page on show: its rows part where it is.
    private func move(to point: CGPoint) {
        let navigator = env.navigator
        let route = navigator.visibleRoute
        let scope = navigator.sheet == nil && navigator.cover == nil ? PhoneSelection.scope(for: route) : nil
        let headings: Bool = if case .list = route { true } else { false }
        env.plusDrag.move(to: point, scope: scope, rows: scope.map(env.selection.rows(in:)) ?? [], headings: headings)
    }

    /// New task where the + was dropped: in the list of the row it went
    /// beside, after that row (or before the first), dated as the page
    /// dates its tasks; a heading on a list's left edge; or the Inbox.
    private func request(for target: PhonePlusDrag.Target) -> CaptureRequest {
        let navigator = env.navigator
        guard case let .gap(_, before, after, heading) = target else {
            return CaptureRequest(listID: navigator.inboxListID)
        }
        let anchor = (after ?? before).flatMap { env.store.block(id: $0) }
        var request: CaptureRequest
        switch navigator.visibleRoute {
        case let .list(id): request = CaptureRequest(listID: id)
        case .inbox: request = CaptureRequest(listID: navigator.inboxListID)
        case .upcoming:
            request = navigator.captureRequest
            request.listID = anchor?.listID ?? request.listID
            if request.someday != true { request.dueDay = anchor?.dueDate ?? request.dueDay }
        case .calendar: request = CaptureRequest(listID: anchor?.listID, dueDay: anchor?.dueDate)
        default: request = CaptureRequest(listID: anchor?.listID, dueToday: true)
        }
        request.placeAfter = after
        request.placeBefore = after == nil ? before : nil
        if heading { request.makesHeading = true }
        return request
    }

    private var captureLabel: String {
        guard let listID = env.navigator.captureRequest.listID, let list = env.store.list(id: listID),
              !list.isEffectivelyArchived else { return "New task" }
        return "New task in \(list.displayTitle)"
    }
}

/// The app's tray, where the view it's in draws it.
struct TrayHost: View {
    var announces = true
    /// A toast this host leaves to another: the page's, already up when the
    /// date sheet over it opened. One that takes its place rises here.
    var ignoring: TrayMessage.ID?
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olStyle) private var style

    var body: some View {
        let tray = env.tray
        let shown = tray.message.flatMap { $0.id == ignoring ? nil : $0 }
        ZStack {
            if let message = shown {
                OLTrayView(message: message, action: { tray.performAction() }, dismiss: { tray.dismiss(message.id) },
                           announces: announces)
                    .id(message.id)
                    .padding(.horizontal, OLMetrics.gutter)
                    // Rises 12 pt as it fades in, and leaves fading down.
                    .transition(style.reduceMotion ? .opacity
                        : .asymmetric(insertion: .offset(y: 12).combined(with: .opacity),
                                      removal: .offset(y: 10).combined(with: .opacity)))
            }
        }
        // The outgoing toast crosses the dock while animating away. Once
        // dismissed it must not swallow a tap intended for the tab below.
        .allowsHitTesting(shown != nil)
        .animation(style.fading(OLStyle.snappy), value: shown?.id)
    }
}

/// Calendar's two depths, the seven days and a day's hours, as one zoom
/// (DESIGN.md, "Motion"):
/// pinching out of the days grows them and brings the hours up through
/// them as the fingers spread, pinching in on the hours does the reverse,
/// and letting go settles on whichever is nearer. A tap on a day's name or
/// the hours' "7 days" goes the same way at once. Reduce Motion cross-fades
/// instead of scaling.
private struct CalendarZoom: View {
    let navigator: PhoneNavigator
    @Environment(\.olStyle) private var style
    /// How far a pinch under way has gone toward the other depth, 0…1. A
    /// pinch that's cancelled springs back (`body`'s animation).
    @GestureState private var pinch: Double?
    /// Where the zoom is, 0 for the days and 1 for the hours.
    @State private var depth: Double = 0
    /// Pinches just ended, however they ended: for a moment after, the
    /// fingers lifting don't tap the page under them.
    @State private var settling = 0

    var body: some View {
        let hours = navigator.calendarMode == .hours
        let target: Double = hours ? 1 : 0
        let shown = pinch.map { hours ? 1 - $0 : $0 } ?? target
        // From the moment a pinch is seen until just after it ends, neither
        // depth takes a touch: the pinch's fingers are no tap.
        let touchable = pinch == nil && settling == 0
        // Each depth's content scales and fades; the header doesn't, and the
        // nearer depth's is the one on show (`OLZoomDepth`).
        let scale = style.reduceMotion ? 0 : 1.0
        ZStack {
            if shown < 1 || depth < 1 {
                CalendarScreen()
                    .environment(\.olZoomDepth, OLZoomDepth(share: 1 - shown, scale: 1 + 0.25 * shown * scale,
                                                            leads: shown < 0.5))
                    .allowsHitTesting(!hours && touchable)
                    .accessibilityHidden(hours)
            }
            if shown > 0 || depth > 0 {
                TimelineScreen()
                    .environment(\.olZoomDepth, OLZoomDepth(share: shown, scale: 1 - 0.15 * (1 - shown) * scale,
                                                            leads: shown >= 0.5))
                    .allowsHitTesting(hours && touchable)
                    .accessibilityHidden(!hours)
            }
        }
        .background(OLGround().ignoresSafeArea())
        // A pinch let go short of the other depth springs back, or with
        // Reduce Motion fades back.
        .animation(pinch == nil ? style.fading(OLStyle.snappy) : nil, value: pinch == nil)
        // Ahead of the rows' own: two fingers on a row pinch, never tap it.
        .highPriorityGesture(
            MagnifyGesture()
                .updating($pinch) { value, pinch, _ in
                    pinch = Self.share(value.magnification, fromHours: hours)
                }
                .onEnded { value in
                    guard Self.share(value.magnification, fromHours: hours) > 0.35 else { return }
                    withAnimation(style.fading(OLStyle.snappy)) {
                        if hours { navigator.showCalendarDays() } else { navigator.openTimeline(on: nil) }
                    }
                }
        )
        // Ended or cancelled alike.
        .onChange(of: pinch == nil) { _, ended in
            guard ended else { return }
            settling += 1
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                settling -= 1
            }
        }
        .onChange(of: target, initial: true) { _, new in
            withAnimation(style.fading(OLStyle.snappy)) { depth = new }
        }
    }

    /// Out of the days, in from the hours: how far toward the other depth.
    static func share(_ magnification: CGFloat, fromHours: Bool) -> Double {
        let share = fromHours ? (1 - magnification) / 0.5 : (magnification - 1) / 0.6
        return min(1, max(0, share))
    }
}
