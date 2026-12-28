//
//  NavigationTests.swift
//  OpenlistiOSTests
//

import Foundation
import Testing
import UIKit
@testable import OpenlistiOS

/// Every screen has a route, and each route is presented the way the design
/// presents it.
@MainActor
struct NavigationTests {
    @Test func explicitVoiceReachesAnExistingTypedCapture() {
        let navigator = PhoneNavigator()
        let original = CaptureRequest(listID: UUID(), dueToday: true)
        navigator.open(.capture(original))
        navigator.open(.capture(CaptureRequest()))
        #expect(navigator.sheet == .capture(original))
        #expect(navigator.captureListenRequestID == nil)
        navigator.open(.capture(CaptureRequest(listens: true)))
        #expect(navigator.sheet == .capture(original))
        #expect(navigator.captureListenRequestID == original.id)
        navigator.captureListenRequestID = nil
        navigator.open(.capture(CaptureRequest(listens: true)))
        #expect(navigator.captureListenRequestID == original.id)
        navigator.dismissSheet()
        #expect(navigator.captureListenRequestID == nil)
    }

    @Test func voiceLinkKeepsThePresentedDraftAndRequestsListening() throws {
        let phone = try TestPhone()
        phone.env.links.windowReady(true)
        let original = CaptureRequest(listID: UUID(), dueToday: true)
        phone.navigator.open(.capture(original))
        #expect(phone.env.links.receive(WidgetLink.captureVoice.url))
        #expect(phone.navigator.sheet == .capture(original))
        #expect(phone.navigator.captureListenRequestID == original.id)
    }

    static let id = UUID()
    static let allRoutes: [PhoneRoute] = [
        .today, .timeline, .activity, .taskDetail(id), .inbox, .triage(.inbox), .lists, .list(id), .find(""),
        .settings, .trash, .working, .capture(CaptureRequest()), .calendar, .taskHistory(id), .planHours, .upcoming,
    ]

    @Test func everyRouteHasItsPresentation() {
        let expected: [PhoneRoute.Presentation] = [
            .tab(.today), .mode(.calendar), .push, .push, .tab(.inbox), .fullScreenCover, .tab(.lists), .push, .push,
            .sheet, .settingsStack, .fullScreenCover, .sheet, .tab(.calendar), .push, .settingsStack, .tab(.upcoming),
        ]
        #expect(Self.allRoutes.map(\.presentation) == expected)
        #expect(Set(Self.allRoutes.map(\.screenIdentifier)).count == Self.allRoutes.count)
    }

    @Test func tabsHaveTheirRoots() {
        #expect(PhoneTab.allCases == [.today, .upcoming, .inbox, .calendar, .lists])
        let navigator = PhoneNavigator()
        for tab in PhoneTab.allCases {
            let root = navigator.root(of: tab)
            navigator.open(root)
            #expect(navigator.tab == tab && root.home == tab && navigator.visibleRoute == root)
            #expect(navigator.path(for: tab).isEmpty)
        }
        navigator.open(.inbox)
        #expect(navigator.listsPath.isEmpty && navigator.todayPath.isEmpty)
        navigator.open(.taskDetail(Self.id))
        #expect(navigator.inboxPath == [.taskDetail(Self.id)])
        #expect(navigator.screen(below: .taskDetail(Self.id)) == .inbox)
        navigator.open(.calendar)
        #expect(navigator.visibleRoute == .calendar)
        navigator.open(.taskDetail(Self.id))
        #expect(navigator.calendarPath == [.taskDetail(Self.id)])
        #expect(navigator.screen(below: .taskDetail(Self.id)) == .calendar)
        navigator.select(.calendar)
        #expect(navigator.calendarPath.isEmpty)
    }

    /// A place saved by the four-tab dock comes back on the new tabs: the
    /// Inbox keeps its tab, and Work is on Today.
    @Test func oldTabsDecodeOntoTheNewOnes() throws {
        let decoder = JSONDecoder()
        #expect(try decoder.decode(PhoneTab.self, from: Data(#""inbox""#.utf8)) == .inbox)
        #expect(try decoder.decode(PhoneTab.self, from: Data(#""work""#.utf8)) == .today)
        #expect(try decoder.decode(PhoneTab.self, from: Data(#""calendar""#.utf8)) == .calendar)
    }

    @Test func anotherCaptureRequestKeepsTheCurrentDraft() {
        let navigator = PhoneNavigator()
        let request = CaptureRequest(listID: Self.id, dueToday: true)
        navigator.open(.capture(request))
        navigator.open(.capture(CaptureRequest(listens: true)))
        #expect(navigator.sheet == .capture(request))
        #expect(navigator.captureListenRequestID == request.id, "Over a draft, its own Capture listens")
        navigator.dismissSheet()
        // On its own, saying a task is voice's page (`PhoneVoice`).
        let voice = CaptureRequest(listens: true)
        navigator.open(.capture(voice))
        #expect(navigator.voice == voice)
        #expect(navigator.sheet == nil)
    }

    @Test func hoursReplaceCalendarsDaysInPlace() {
        let navigator = PhoneNavigator()
        navigator.open(.timeline)
        #expect(navigator.tab == .calendar)
        #expect(navigator.calendarPath.isEmpty)
        #expect(navigator.visibleRoute == .timeline)
        navigator.open(.calendar)
        #expect(navigator.calendarMode == .days)
        #expect(navigator.visibleRoute == .calendar)
    }

    @Test func numberedKeysKeepEachPlace() {
        let navigator = PhoneNavigator()
        navigator.openTimeline(on: TestClock.mockupNow)
        navigator.selectPlace(.lists)
        navigator.open(.list(Self.id))
        navigator.open(.taskDetail(Self.id))
        navigator.selectPlace(.today)
        navigator.selectPlace(.today)
        #expect(navigator.scrollToTopRequests(for: .today) == 1)
        navigator.selectPlace(.calendar)
        #expect(navigator.visibleRoute == .timeline && navigator.timelineDay == TestClock.mockupNow)
        navigator.selectPlace(.lists)
        #expect(navigator.listsPath == [.list(Self.id), .taskDetail(Self.id)])
        navigator.selectPlace(.inbox)
        navigator.selectPlace(.today)
        navigator.selectPlace(.inbox)
        #expect(navigator.visibleRoute == .inbox)
        #expect(navigator.listsPath == [.list(Self.id), .taskDetail(Self.id)], "Inbox leaves the list intact")
        navigator.open(.taskDetail(Self.id))
        navigator.selectPlace(.inbox)
        #expect(navigator.inboxPath.isEmpty)
        navigator.taskColumnChanged(fits: true)
        navigator.open(.taskDetail(Self.id))
        navigator.selectPlace(.inbox)
        #expect(navigator.inboxPath == [.taskDetail(Self.id)])
        #expect(navigator.mainPath(for: .inbox).isEmpty)
        navigator.selectPlace(.upcoming)
        #expect(navigator.visibleRoute == .upcoming)
    }

    @Test func pushesGoOnTheStackInFront() {
        let navigator = PhoneNavigator()
        navigator.open(.activity)
        #expect(navigator.todayPath == [.activity])
        navigator.open(.taskDetail(Self.id))
        #expect(navigator.todayPath == [.activity, .taskDetail(Self.id)])
        #expect(navigator.screen(below: .taskDetail(Self.id)) == .activity)
        #expect(navigator.screen(below: .activity) == .today)
        navigator.pop()
        #expect(navigator.visibleRoute == .activity)

        navigator.select(.lists)
        navigator.open(.list(Self.id))
        navigator.open(.find("#travel"))
        #expect(navigator.listsPath == [.list(Self.id), .find("#travel")])
        // The other tab keeps its stack.
        #expect(navigator.todayPath == [.activity])
        // Tapping the tab on show goes back to its root, and at its root to
        // the top of the page.
        navigator.select(.lists)
        #expect(navigator.listsPath.isEmpty)
        #expect(navigator.scrollToTopRequests(for: .lists) == 0)
        navigator.select(.lists)
        #expect(navigator.scrollToTopRequests(for: .lists) == 1)
        #expect(navigator.scrollToTopRequests(for: .today) == 0)
    }

    /// Links between pages, such as a task and its history or Activity and a
    /// task, go back to a page already on the stack rather than piling up.
    @Test func aScreenAlreadyOnTheStackIsGoneBackTo() {
        let navigator = PhoneNavigator()
        navigator.open(.activity)
        navigator.open(.taskDetail(Self.id))
        navigator.open(.taskHistory(Self.id))
        navigator.open(.activity)
        #expect(navigator.todayPath == [.activity])
        navigator.open(.taskDetail(Self.id))
        navigator.open(.taskDetail(Self.id))
        #expect(navigator.todayPath == [.activity, .taskDetail(Self.id)])
        #expect(PhoneNavigator.pushing(.find(""), onto: [.list(Self.id)]) == [.list(Self.id), .find("")])
    }

    @Test func taskDetailHidesTheDock() {
        let navigator = PhoneNavigator()
        #expect(navigator.showsDock)
        navigator.open(.taskDetail(Self.id))
        #expect(!navigator.showsDock)
        // Its History is a page inside the task: no dock there either.
        navigator.open(.taskHistory(Self.id))
        #expect(!navigator.showsDock)
        #expect(!navigator.showsScreenBar)
        navigator.pop()
        navigator.pop()
        #expect(navigator.showsDock)
    }

    /// Beside the iPad's sidebar Settings is the phone's sheet, from Today's
    /// More (`Pad` has no Settings in its sidebar), with Trash and Activity
    /// pushed inside it; a Settings an earlier sidebar left at the bottom
    /// of a stack goes back into its sheet, with what's open inside it, as
    /// the window appears.
    @Test func settingsIsASheetBesideTheSidebar() {
        let navigator = PhoneNavigator()
        navigator.layoutChanged(usesSidebar: true)
        navigator.open(.settings)
        #expect(navigator.sheet == .settings)
        #expect(navigator.path(for: navigator.tab).isEmpty)
        navigator.open(.trash)
        #expect(navigator.settingsPath == [.trash])

        var place = PhoneNavigator.Place()
        place.tab = .lists
        place.lists = [.settings, .trash]
        let restored = PhoneNavigator()
        restored.restore(place, today: .now, hasWork: false)
        #expect(restored.listsPath == [.settings, .trash])
        restored.layoutChanged(usesSidebar: true)
        #expect(restored.listsPath.isEmpty)
        #expect(restored.sheet == .settings && restored.settingsPath == [.trash])
    }

    /// Capture restored or open as the window gains or loses the sidebar is
    /// handed over: the popover or sheet up closes, then the other opens
    /// with the same request; restoring it at launch just shows it.
    @Test func captureMovesBetweenThePopoverAndTheSheet() async {
        let navigator = PhoneNavigator()
        var place = PhoneNavigator.Place()
        let request = CaptureRequest(dueToday: true)
        place.sheet = .capture(request)
        navigator.restore(place, today: .now, hasWork: false)
        navigator.layoutChanged(usesSidebar: true)
        #expect(navigator.sheet == .capture(request), "At launch it stays as it was")

        navigator.layoutChanged(usesSidebar: false)
        #expect(navigator.sheet == nil, "The popover closes first")
        await navigator.waitingModalPresented()
        #expect(navigator.sheet == .capture(request))
        navigator.layoutChanged(usesSidebar: true)
        await navigator.waitingModalPresented()
        #expect(navigator.sheet == .capture(request))
        navigator.layoutChanged(usesSidebar: true)
        #expect(navigator.sheet == .capture(request), "No change, nothing moves")
    }

    /// The window's covering, which the iPad's key catcher keeps, is let go
    /// as the window takes the dock, which has no catcher to say so.
    @Test func theDockLetsTheWindowsCoveringGo() {
        let navigator = PhoneNavigator()
        navigator.layoutChanged(usesSidebar: true)
        navigator.windowCovered(true)
        #expect(navigator.windowIsCovered)
        navigator.layoutChanged(usesSidebar: true)
        #expect(navigator.windowIsCovered, "Still the sidebar: the catcher's word stands")
        navigator.layoutChanged(usesSidebar: false)
        #expect(!navigator.windowIsCovered)
    }

    /// A Triage cover restored into a window that turns out narrow stays a
    /// cover; widened to the sidebar it becomes the Inbox's page.
    @Test func triageStaysACoverInANarrowWindow() {
        var place = PhoneNavigator.Place()
        place.cover = .triage
        place.tab = .lists
        place.lists = [.inbox]
        let narrow = PhoneNavigator()
        narrow.restore(place, today: .now, hasWork: false)
        narrow.layoutChanged(usesSidebar: false)
        #expect(narrow.cover == .triage)
        #expect(narrow.tab == .inbox && narrow.listsPath.isEmpty)
        narrow.layoutChanged(usesSidebar: true)
        #expect(narrow.cover == nil)
        #expect(narrow.inboxPath == [.triage(.inbox)])
    }

    /// Beside the sidebar Triage is the Inbox's page, not a cover over the
    /// window, whether asked for from a screen or a link; a cover asked for
    /// before the window knew its layout moves there too.
    @Test func triageIsTheInboxsPageBesideTheSidebar() {
        let navigator = PhoneNavigator()
        navigator.layoutChanged(usesSidebar: true)
        navigator.open(.triage(.undated))
        #expect(navigator.cover == nil)
        #expect(navigator.tab == .inbox && navigator.inboxPath == [.triage(.undated)])
        #expect(navigator.triageMode == .undated)
        navigator.show(.triage(.inbox))
        #expect(navigator.cover == nil && navigator.inboxPath == [.triage(.inbox)])

        let launched = PhoneNavigator()
        launched.show(.triage(.inbox))
        #expect(launched.cover == .triage)
        launched.layoutChanged(usesSidebar: true)
        #expect(launched.cover == nil && launched.inboxPath == [.triage(.inbox)])
    }

    @Test func settingsIsASheetWithItsOwnStack() {
        let navigator = PhoneNavigator()
        navigator.open(.settings)
        #expect(navigator.sheet == .settings)
        #expect(navigator.visibleRoute == .settings)
        navigator.open(.trash)
        #expect(navigator.settingsPath == [.trash])
        #expect(navigator.visibleRoute == .trash)
        #expect(navigator.screen(below: .trash) == .settings)
        navigator.open(.activity)
        #expect(navigator.settingsPath == [.trash, .activity])
        #expect(navigator.todayPath.isEmpty)
        navigator.dismissSheet()
        navigator.open(.trash)
        #expect(navigator.sheet == .settings)
        #expect(navigator.settingsPath == [.trash])
    }

    @Test func workingAndTriageCoverEverything() {
        let navigator = PhoneNavigator()
        navigator.open(.working)
        #expect(navigator.cover == .working)
        #expect(navigator.visibleRoute == .working)
        // A screen opened from a cover pushes inside it, and Back comes back
        // to the cover's own screen.
        navigator.open(.taskDetail(Self.id))
        #expect(navigator.cover == .working)
        #expect(navigator.coverPath == [.taskDetail(Self.id)])
        #expect(navigator.visibleRoute == .taskDetail(Self.id))
        #expect(navigator.screen(below: .taskDetail(Self.id)) == .working)
        #expect(navigator.todayPath.isEmpty)
        // Working asked for again comes back to the timer.
        navigator.open(.working)
        #expect(navigator.cover == .working && navigator.coverPath.isEmpty)
        navigator.open(.taskDetail(Self.id))
        navigator.pop()
        #expect(navigator.coverPath.isEmpty && navigator.cover == .working)
        navigator.open(.taskDetail(Self.id))
        navigator.dismissCover()
        #expect(navigator.coverPath.isEmpty)
        navigator.open(.triage(.inbox))
        #expect(navigator.cover == .triage)
    }

    /// A link to Working while the Settings sheet is up waits for it to go:
    /// the root presents one modal at a time.
    @Test func aCoverWaitsForTheModalOnShowToClose() async {
        let navigator = PhoneNavigator()
        navigator.open(.settings)
        navigator.show(.working)
        #expect(navigator.sheet == nil && navigator.cover == nil)
        await navigator.waitingModalPresented()
        #expect(navigator.cover == .working)
        // And a sheet waits for a cover the same way.
        navigator.open(.capture(CaptureRequest()))
        #expect(navigator.cover == nil && navigator.sheet == nil)
        await navigator.waitingModalPresented()
        guard case .capture = navigator.sheet else { Issue.record("No capture sheet"); return }
    }

    @Test func captureTakesTheListOnShow() {
        let navigator = PhoneNavigator()
        #expect(navigator.captureRequest.listID == nil)
        navigator.select(.lists)
        navigator.open(.list(Self.id))
        #expect(navigator.captureRequest.listID == Self.id)
        navigator.open(.capture(navigator.captureRequest))
        guard case let .capture(request) = navigator.sheet else { Issue.record("No capture sheet"); return }
        #expect(request.listID == Self.id)
    }

    @Test func upcomingKeepsItsFiltersAndCapturesOnThePickedDay() throws {
        let navigator = PhoneNavigator()
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: .now)
        navigator.planningClock = { (now, calendar) }
        navigator.openUpcoming(.week)
        let end = try #require(calendar.dateInterval(of: .weekOfYear, for: now)?.end)
        let day = try #require(calendar.date(byAdding: .day, value: 2, to: end))
        let labelID = UUID()
        let filters = UpcomingFilters(listID: Self.id, labelID: labelID, flagged: true, offset: 1, slice: day)
        navigator.plan.filters = filters
        #expect(navigator.captureRequest.dueDay == day)
        #expect(navigator.captureRequest.listID == Self.id)
        navigator.select(.lists)
        navigator.open(.list(Self.id))
        navigator.select(.upcoming)
        #expect(navigator.listsPath == [.list(Self.id)])
        let place = try JSONEncoder().encode(navigator.place)
        let restored = PhoneNavigator()
        restored.planningClock = { (now, calendar) }
        restored.restore(try JSONDecoder().decode(PhoneNavigator.Place.self, from: place), today: now, hasWork: false)
        #expect(restored.visibleRoute == .upcoming && restored.captureRequest.dueDay == day)
        #expect(restored.plan.filters == filters)
        #expect(restored.captureRequest.labelID == labelID)
        restored.openUpcoming(.someday)
        #expect(restored.captureRequest.someday == true)
        #expect(restored.captureRequest.defaultDay(now: now) == nil)
        #expect(restored.captureRequest.listID == nil && restored.captureRequest.labelID == nil)
        restored.openUpcoming(.month)
        #expect(restored.tab == .upcoming && restored.upcomingPath.isEmpty)
        #expect(restored.plan.period == .month)
        #expect(restored.captureRequest.dueDay == now)
    }

    @Test func linksLandFromAnywhere() {
        let navigator = PhoneNavigator()
        navigator.open(.settings)
        let list = UUID()
        navigator.show(.taskDetail(Self.id), in: list)
        #expect(navigator.sheet == nil)
        #expect(navigator.tab == .lists)
        #expect(navigator.listsPath == [.list(list), .taskDetail(Self.id)])

        let inbox = UUID()
        navigator.inboxListID = inbox
        navigator.show(.taskDetail(Self.id), in: inbox)
        #expect(navigator.tab == .inbox)
        #expect(navigator.inboxPath == [.taskDetail(Self.id)])
        #expect(navigator.listsPath == [.list(list), .taskDetail(Self.id)])

        navigator.show(.inbox)
        #expect(navigator.tab == .inbox && navigator.inboxPath.isEmpty)

        navigator.show(.triage(.inbox))
        #expect(navigator.cover == .triage)
        #expect(navigator.tab == .inbox && navigator.inboxPath.isEmpty, "Triage closes onto the Inbox")
    }

    /// Triage opens on the pass asked for, and asked for the other while
    /// it's up, switches to it in place.
    @Test func triageOpensOnEitherPass() {
        let navigator = PhoneNavigator()
        navigator.open(.triage(.undated))
        #expect(navigator.cover == .triage)
        #expect(navigator.visibleRoute == .triage(.undated))
        navigator.open(.triage(.inbox))
        #expect(navigator.cover == .triage)
        #expect(navigator.visibleRoute == .triage(.inbox))
        // The switch on screen sets the mode, which the route follows.
        navigator.triageMode = .undated
        #expect(navigator.visibleRoute == .triage(.undated))
        navigator.dismissCover()
        navigator.select(.lists)
        navigator.show(.triage(.undated))
        #expect(navigator.cover == .triage && navigator.triageMode == .undated)
        #expect(PhoneRoute.triage(.undated).presentation == .fullScreenCover)
        #expect(PhoneRoute.triage(.undated).screenIdentifier == PhoneRoute.triage(.inbox).screenIdentifier)
    }

    @Test func repairFollowsMergesAndDropsWhatsGone() {
        let navigator = PhoneNavigator()
        let merged = UUID(), canonical = UUID(), gone = UUID()
        navigator.listsPath = [.list(merged), .taskDetail(Self.id), .find("")]
        navigator.todayPath = [.activity, .taskDetail(gone)]
        navigator.repair(list: { $0 == merged ? canonical : nil }, taskExists: { $0 == Self.id })
        #expect(navigator.listsPath == [.list(canonical), .taskDetail(Self.id), .find("")])
        #expect(navigator.todayPath == [.activity])
    }

    /// Everything on show goes away for a link, a notification or a cover,
    /// and the screens' own sheets hear it, so none stays over a page that
    /// changed under it.
    @Test func arrivalsAreCounted() {
        let navigator = PhoneNavigator()
        navigator.open(.taskDetail(Self.id))
        let before = navigator.arrivals
        navigator.show(.inbox)
        #expect(navigator.arrivals > before)
        let shown = navigator.arrivals
        navigator.open(.taskDetail(Self.id))
        #expect(navigator.arrivals == shown)
    }

    // MARK: Restoring

    /// Today is always today; Calendar's hours keep the day they browse,
    /// and captures from each default to the day they show.
    @Test func todayIsTodayAndTheHoursKeepTheirDay() throws {
        let navigator = PhoneNavigator()
        let now = TestClock.mockupNow
        let calendar = TestClock.calendar
        let today = calendar.startOfDay(for: now)
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        navigator.openTimeline(on: tomorrow)
        #expect(navigator.visibleRoute == .timeline)
        #expect(navigator.selectedDay(now: now, calendar: calendar) == tomorrow)
        #expect(navigator.captureRequest.defaultDay(now: now) == tomorrow)

        navigator.select(.today)
        #expect(navigator.visibleRoute == .today)
        #expect(navigator.captureRequest.defaultDay(now: now) == now)

        navigator.select(.lists)
        #expect(navigator.captureRequest.defaultDay(now: now) == nil)
        navigator.open(.inbox)
        #expect(navigator.captureRequest.defaultDay(now: now) == nil)
        navigator.showCalendarDays()
        #expect(navigator.captureRequest.defaultDay(now: now) == now)

        navigator.openTimeline(on: nil)
        navigator.selectDay(now, now: now, calendar: calendar)
        #expect(navigator.timelineDay == nil)
        #expect(navigator.selectedDay(now: now, calendar: calendar) == today)
        #expect(navigator.captureRequest.defaultDay(now: now) == now)
    }

    /// Where the phone was survives encoding, as the scene keeps it, and
    /// comes back as it was.
    @Test func aPlaceComesBackAsItWas() throws {
        let navigator = PhoneNavigator()
        navigator.select(.lists)
        navigator.open(.list(Self.id))
        navigator.open(.taskDetail(Self.id))
        navigator.select(.today)
        navigator.openTimeline(on: TestClock.mockupNow.addingTimeInterval(86_400))
        navigator.captureDraft = CaptureDraft(text: "Book flights fri", listID: Self.id, dueDate: .cleared,
                                              deadline: TestClock.mockupNow, literals: ["fri"],
                                              defaultDay: .init(date: nil))
        let data = try JSONEncoder().encode(navigator.place)

        let restored = PhoneNavigator()
        #expect(restored.isAtLaunch)
        restored.restore(try JSONDecoder().decode(PhoneNavigator.Place.self, from: data),
                         today: TestClock.calendar.startOfDay(for: TestClock.mockupNow), hasWork: false)
        #expect(restored.tab == .calendar)
        #expect(restored.calendarMode == .hours)
        #expect(restored.timelineDay == navigator.timelineDay)
        #expect(restored.listsPath == [.list(Self.id), .taskDetail(Self.id)])
        #expect(restored.captureDraft == navigator.captureDraft)
        #expect(!restored.isAtLaunch)
    }

    /// A draft saved before Capture kept deadlines and words kept as text
    /// reads back without them.
    @Test func anOlderCaptureDraftReadsBack() throws {
        let json = #"{"text":"Book flights","dueDate":{"automatic":{}}}"#
        let draft = try JSONDecoder().decode(CaptureDraft.self, from: Data(json.utf8))
        #expect(draft.text == "Book flights" && draft.deadline == nil && draft.literals == nil)
    }

    /// Inbox returns to its own tab and Work reopens on Today. Older
    /// pushes of Inbox move to its tab along with the pages above it.
    @Test func placesSavedByTheFourTabDockComeBack() throws {
        let id = Self.id.uuidString
        let today = TestClock.calendar.startOfDay(for: TestClock.mockupNow)
        func restored(_ json: String) throws -> PhoneNavigator {
            let place = try JSONDecoder().decode(PhoneNavigator.Place.self, from: Data(json.utf8))
            let navigator = PhoneNavigator()
            navigator.restore(place, today: today, hasWork: false)
            return navigator
        }
        let inbox = try restored("""
        {"tab":"inbox","today":[{"activity":{}}],"inbox":[{"taskDetail":{"_0":"\(id)"}}],"lists":[],
         "work":[],"showsTimeline":false,"settingsPath":[],"coverPath":[],"triageMode":"inbox"}
        """)
        #expect(inbox.tab == .inbox)
        #expect(inbox.inboxPath == [.taskDetail(Self.id)])
        #expect(inbox.todayPath == [.activity])

        let stacked = try restored("""
        {"tab":"lists","today":[{"activity":{}}],
         "lists":[{"list":{"_0":"\(id)"}},{"inbox":{}},{"taskDetail":{"_0":"\(id)"}}],"calendar":[]}
        """)
        #expect(stacked.tab == .inbox && stacked.inboxPath == [.taskDetail(Self.id)])
        #expect(stacked.listsPath == [.list(Self.id)] && stacked.todayPath == [.activity])

        let work = try restored("""
        {"tab":"work","today":[],"inbox":[],"lists":[{"list":{"_0":"\(id)"}}],
         "work":[{"work":{}},{"taskDetail":{"_0":"\(id)"}}],"showsTimeline":false,"settingsPath":[],
         "coverPath":[],"triageMode":"undated"}
        """)
        #expect(work.tab == .today)
        #expect(work.todayPath == [.taskDetail(Self.id)], "Work's own route is gone; its pushed page stays")
        #expect(work.listsPath == [.list(Self.id)])
        #expect(work.triageMode == .undated)

        // Work at its root, over an older Today stack: Today's root, not that stack.
        let workRoot = try restored("""
        {"tab":"work","today":[{"activity":{}}],"inbox":[],"lists":[],
         "work":[{"work":{}}],"showsTimeline":false,"settingsPath":[],"coverPath":[],"triageMode":"inbox"}
        """)
        #expect(workRoot.tab == .today && workRoot.todayPath.isEmpty)

        // Only a tab, as the leanest place the old dock wrote.
        let bare = try restored(#"{"tab":"lists"}"#)
        #expect(bare.tab == .lists && bare.listsPath.isEmpty && bare.calendarMode == .days)
    }

    /// Only what can still be shown comes back: screens pushed where they
    /// belong, a day not yet past, Working while there's work, and a Capture
    /// that waits to be asked before it listens.
    @Test func aPlaceKeepsOnlyWhatCanStillBeShown() {
        let today = TestClock.calendar.startOfDay(for: TestClock.mockupNow)
        var place = PhoneNavigator.Place()
        place.today = [.activity, .settings, .working, .taskDetail(Self.id)]
        place.showsTimeline = true
        place.timelineDay = today.addingTimeInterval(-86_400)
        place.cover = .working
        place.coverPath = [.taskDetail(Self.id)]
        let navigator = PhoneNavigator()
        navigator.restore(place, today: today, hasWork: false)
        #expect(navigator.todayPath == [.activity, .taskDetail(Self.id)])
        #expect(navigator.timelineDay == nil)
        #expect(navigator.cover == nil && navigator.coverPath.isEmpty)
        let working = PhoneNavigator()
        working.restore(place, today: today, hasWork: true)
        #expect(working.cover == .working && working.coverPath == [.taskDetail(Self.id)])

        var capturing = PhoneNavigator.Place()
        capturing.sheet = .capture(CaptureRequest(listID: Self.id, listens: true))
        let capture = PhoneNavigator()
        capture.restore(capturing, today: today, hasWork: false)
        guard case let .capture(request) = capture.sheet else { Issue.record("No capture sheet"); return }
        #expect(!request.listens && request.listID == Self.id)

        var settings = PhoneNavigator.Place()
        settings.sheet = .settings
        settings.settingsPath = [.trash, .capture(CaptureRequest()), .planHours]
        let set = PhoneNavigator()
        set.restore(settings, today: today, hasWork: false)
        #expect(set.sheet == .settings && set.settingsPath == [.trash, .planHours])

        // Settings the iPad's sidebar put at the bottom of a stack stays,
        // with the pages inside it.
        var sidebar = PhoneNavigator.Place()
        sidebar.tab = .lists
        sidebar.lists = [.settings, .trash, .working]
        let pad = PhoneNavigator()
        pad.restore(sidebar, today: today, hasWork: false)
        #expect(pad.listsPath == [.settings, .trash])
    }

    @Test func legacySavedPlaceKeepsCaptureDraftAndBecomesScoped() throws {
        let list = UUID()
        var place = PhoneNavigator.Place()
        place.tab = .lists
        place.lists = [.list(list)]
        place.sheet = .capture(CaptureRequest(listID: list))
        place.captureDraft = CaptureDraft(text: "Unfinished task", listID: list, note: "Unfinished note")
        let legacy = try JSONEncoder().encode(place)
        let read = try #require(PhoneEnvironment.readSavedPlace(legacy, library: "current"))
        #expect(read.legacy)
        #expect(read.place == place)

        let phone = try TestPhone(seeded: true, restoresPlacesOverride: true)
        let realList = try #require(phone.list("Weekend in Kyoto"))
        place.lists = [.list(realList.id), .taskDetail(UUID())]
        place.sheet = .capture(CaptureRequest(listID: realList.id))
        place.captureDraft?.listID = realList.id
        let migrated = try #require(phone.env.windowAppeared(restoring: JSONEncoder().encode(place)))
        #expect(phone.navigator.listsPath == [.list(realList.id)]) // missing task was repaired
        #expect(phone.navigator.captureDraft == place.captureDraft)
        let wrapper = try #require(JSONSerialization.jsonObject(with: migrated) as? [String: Any])
        let scope = try #require(wrapper["library"] as? String)
        let reread = try #require(PhoneEnvironment.readSavedPlace(migrated, library: scope))
        #expect(!reread.legacy)
        #expect(reread.place == phone.navigator.place)
        #expect(PhoneEnvironment.readSavedPlace(migrated, library: "other")?.legacy == nil)
    }

    @Test func fourTabLegacyPlaceMigratesItsDraft() throws {
        for oldTab in ["inbox", "work"] {
            let phone = try TestPhone(seeded: true, restoresPlacesOverride: true)
            let list = try #require(phone.list("Weekend in Kyoto"))
            let draft = CaptureDraft(text: "Unfinished tomorrow", listID: list.id, dueDate: .cleared,
                                     note: "Keep this note", deadline: TestClock.mockupNow, literals: ["tomorrow"])
            let draftObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(draft))
            let legacy: [String: Any] = ["tab": oldTab, "today": [], "inbox": [], "lists": [],
                                         "work": [], "showsTimeline": false, "settingsPath": [],
                                         "coverPath": [], "triageMode": "inbox", "captureDraft": draftObject]
            let data = try JSONSerialization.data(withJSONObject: legacy)
            let migrated = try #require(phone.env.windowAppeared(restoring: data))
            #expect(phone.navigator.captureDraft == draft)
            #expect(phone.navigator.tab == (oldTab == "inbox" ? .inbox : .today))
            #expect(phone.navigator.inboxPath.isEmpty && phone.navigator.listsPath.isEmpty)
            #expect(phone.navigator.visibleRoute == (oldTab == "inbox" ? .inbox : .today))
            let scoped = try #require(JSONSerialization.jsonObject(with: migrated) as? [String: Any])
            let library = try #require(scoped["library"] as? String)
            let reread = try #require(PhoneEnvironment.readSavedPlace(migrated, library: library))
            #expect(!reread.legacy && reread.place == phone.navigator.place)
        }
    }

    @Test func olderBarePlaceMigratesDraftWithoutNewerFields() throws {
        let phone = try TestPhone(seeded: true, restoresPlacesOverride: true)
        let list = try #require(phone.list("Weekend in Kyoto"))
        let json = """
        {"tab":"inbox","today":[],"inbox":[],"lists":[],"work":[],"showsTimeline":false,
         "settingsPath":[],"coverPath":[],"triageMode":"inbox",
         "captureDraft":{"text":"Unfinished task","listID":"\(list.id.uuidString)",
                         "dueDate":{"automatic":{}},"note":"Unfinished note"}}
        """
        let migrated = try #require(phone.env.windowAppeared(restoring: Data(json.utf8)))
        let draft = try #require(phone.navigator.captureDraft)
        #expect(draft.text == "Unfinished task" && draft.note == "Unfinished note" && draft.listID == list.id)
        #expect(draft.deadline == nil && draft.literals == nil)
        let scoped = try #require(JSONSerialization.jsonObject(with: migrated) as? [String: Any])
        let library = try #require(scoped["library"] as? String)
        #expect(PhoneEnvironment.readSavedPlace(migrated, library: library)?.place.captureDraft == draft)
    }

    @Test func oldTimelineRestoresInCalendarWithoutMovingModernToday() throws {
        let legacy = #"{"tab":"today","today":[{"activity":{}}],"inbox":[],"lists":[],"work":[],"showsTimeline":true}"#
        let phone = try TestPhone(restoresPlacesOverride: true)
        let migrated = try #require(phone.env.windowAppeared(restoring: Data(legacy.utf8)))
        #expect(phone.navigator.tab == .calendar && phone.navigator.calendarMode == .hours)
        #expect(phone.navigator.calendarPath == [.activity] && phone.navigator.todayPath.isEmpty)
        let scope = try #require((JSONSerialization.jsonObject(with: migrated) as? [String: Any])?["library"] as? String)
        #expect(PhoneEnvironment.readSavedPlace(migrated, library: scope)?.place == phone.navigator.place)

        let scopedPhone = try TestPhone(restoresPlacesOverride: true)
        let initial = try #require(scopedPhone.env.savedPlace(PhoneNavigator.Place()))
        let ownScope = try #require((JSONSerialization.jsonObject(with: initial) as? [String: Any])?["library"] as? String)
        let legacyObject = try JSONSerialization.jsonObject(with: Data(legacy.utf8))
        let scoped = try JSONSerialization.data(withJSONObject: ["library": ownScope, "place": legacyObject])
        #expect(scopedPhone.env.windowAppeared(restoring: scoped) == nil)
        #expect(scopedPhone.navigator.tab == .calendar && scopedPhone.navigator.calendarPath == [.activity])

        let inactive = legacy.replacingOccurrences(of: #""tab":"today""#, with: #""tab":"lists""#)
        let inactivePlace = try JSONDecoder().decode(PhoneNavigator.Place.self, from: Data(inactive.utf8))
        #expect(inactivePlace.tab == .lists && inactivePlace.calendar == [.activity] && inactivePlace.today.isEmpty)
        let work = #"{"tab":"work","today":[{"activity":{}}],"inbox":[],"lists":[],"work":[{"taskDetail":{"_0":"00000000-0000-0000-0000-000000000001"}}],"showsTimeline":true}"#
        let workPlace = try JSONDecoder().decode(PhoneNavigator.Place.self, from: Data(work.utf8))
        #expect(workPlace.tab == .today && workPlace.calendar == [.activity])
        #expect(workPlace.today == [.taskDetail(UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)])
        let modern = #"{"tab":"today","today":[{"activity":{}}],"calendar":[],"showsTimeline":true}"#
        let modernPlace = try JSONDecoder().decode(PhoneNavigator.Place.self, from: Data(modern.utf8))
        #expect(modernPlace.tab == .today && modernPlace.today == [.activity] && modernPlace.calendar.isEmpty)
    }

    @Test func savedPlaceDoesNotOverrideLaunchRouteOrAnotherLibrary() throws {
        let first = try TestPhone(restoresPlacesOverride: true)
        var saved = PhoneNavigator.Place()
        saved.tab = .lists
        let data = try #require(first.env.savedPlace(saved))
        let other = try TestPhone(restoresPlacesOverride: true)
        #expect(other.env.windowAppeared(restoring: data) == nil)
        #expect(other.navigator.tab == .today)

        let routed = try TestPhone(restoresPlacesOverride: true)
        routed.navigator.open(.inbox)
        let legacy = try JSONEncoder().encode(saved)
        #expect(routed.env.windowAppeared(restoring: legacy) == nil)
        #expect(routed.navigator.tab == .inbox && routed.navigator.inboxPath.isEmpty && routed.navigator.todayPath.isEmpty)

        let matched = try TestPhone(restoresPlacesOverride: true)
        let scoped = try #require(matched.env.savedPlace(saved))
        #expect(matched.env.windowAppeared(restoring: scoped) == nil)
        #expect(matched.navigator.tab == .lists)

        let review = try TestPhone(restoresPlacesOverride: false)
        #expect(review.env.windowAppeared(restoring: legacy) == nil)
        #expect(review.navigator.tab == .today)
    }

    @Test func invalidSavedPlacesCannotBypassLibraryScope() throws {
        let raw = try JSONEncoder().encode(PhoneNavigator.Place())
        var object = try #require(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        // A broken scoped wrapper must not fall through to a bare Place even
        // when it also contains all of the old top-level keys.
        object["library"] = "other"
        object["place"] = "invalid"
        let invalid = try JSONSerialization.data(withJSONObject: object)
        #expect(PhoneEnvironment.readSavedPlace(invalid, library: "current")?.legacy == nil)
        #expect(PhoneEnvironment.readSavedPlace(Data("not json".utf8), library: "current")?.legacy == nil)
        for json in ["{}", #"{"junk":1}"#, #"{"tab":"unknown"}"#, #"{"tab":123}"#] {
            #expect(PhoneEnvironment.readSavedPlace(Data(json.utf8), library: "current") == nil)
        }
        #expect(PhoneEnvironment.readSavedPlace(Data(#"{"tab":"lists"}"#.utf8), library: "current")?.legacy == true)
    }

    /// A review session starts where its launch variables say: the window's
    /// appearing opens links but puts no saved place back.
    @Test func reviewSessionsDontRestore() throws {
        let phone = try TestPhone()
        var place = PhoneNavigator.Place()
        place.tab = .lists
        phone.env.windowAppeared(restoring: phone.env.savedPlace(place))
        #expect(phone.navigator.tab == .today)
        #expect(phone.env.hasShownWindow)
    }

    /// On a wide iPad a task opens in a column beside the page it came from:
    /// the stack keeps both, the page's stack shows the page, another task
    /// takes the column's place, its history pushes inside it, anything else
    /// goes on the page beside it, and capture keeps that page's list.
    @Test func aWideWindowOpensATaskBesideItsPage() {
        let navigator = PhoneNavigator()
        let list = UUID(), other = UUID(), child = UUID()
        navigator.layoutChanged(usesSidebar: true)
        navigator.taskColumnChanged(fits: true)
        navigator.show(.list(list))
        navigator.open(.taskDetail(Self.id))
        #expect(navigator.listsPath == [.list(list), .taskDetail(Self.id)])
        #expect(navigator.mainPath(for: .lists) == [.list(list)])
        #expect(navigator.taskColumn(for: .lists) == [.taskDetail(Self.id)])
        #expect(navigator.showsTaskColumn)
        #expect(navigator.captureRequest.listID == list)

        navigator.open(.taskDetail(other))
        #expect(navigator.listsPath == [.list(list), .taskDetail(other)])
        navigator.open(.taskHistory(other))
        #expect(navigator.taskColumn(for: .lists) == [.taskDetail(other), .taskHistory(other)])
        navigator.pop()
        #expect(navigator.taskColumn(for: .lists) == [.taskDetail(other)])
        navigator.open(.taskDetail(child))
        navigator.closeTaskColumn()
        #expect(navigator.listsPath == [.list(list)])

        // A swipe back on the page takes its column with it.
        navigator.open(.taskDetail(Self.id))
        navigator.setMainPath([], for: .lists)
        #expect(navigator.listsPath.isEmpty)

        // Anything else goes on the page, closing the column.
        navigator.show(.list(list))
        navigator.open(.taskDetail(Self.id))
        navigator.open(.find("#travel"))
        #expect(navigator.listsPath == [.list(list), .find("#travel")])

        // Narrower, the task pushes over the page as on the phone.
        navigator.open(.taskDetail(Self.id))
        navigator.taskColumnChanged(fits: false)
        #expect(navigator.mainPath(for: .lists) == navigator.listsPath)
        #expect(navigator.taskColumn(for: .lists).isEmpty)
        navigator.open(.taskDetail(other))
        #expect(navigator.listsPath == [.list(list), .find("#travel"), .taskDetail(Self.id), .taskDetail(other)])
    }

    /// The column splits off only task pages on top of the stack.
    @Test func theTaskColumnTakesTheTaskPagesOnTop() {
        let list = UUID(), other = UUID()
        #expect(PhoneNavigator.taskColumnStart(in: []) == nil)
        #expect(PhoneNavigator.taskColumnStart(in: [.list(list)]) == nil)
        #expect(PhoneNavigator.taskColumnStart(in: [.taskDetail(Self.id)]) == 0)
        #expect(PhoneNavigator.taskColumnStart(in: [.list(list), .taskDetail(Self.id), .taskHistory(Self.id)]) == 1)
        #expect(PhoneNavigator.taskColumnStart(in: [.taskDetail(other), .find(""), .taskDetail(Self.id)]) == 2)
        #expect(PhoneNavigator.taskColumnStart(in: [.taskDetail(Self.id), .list(list)]) == nil)
    }

    /// A task's page closed by sending it to Trash opens again with Undo,
    /// unless the user has moved on.
    @Test func undoingATrashFromItsPageReopensIt() {
        let navigator = PhoneNavigator()
        let list = UUID()
        navigator.select(.lists)
        navigator.open(.list(list))
        navigator.open(.taskDetail(Self.id))
        navigator.closeTrashedPage(of: Self.id)
        #expect(navigator.listsPath == [.list(list)])
        navigator.reopenTrashedPage(taskExists: { _ in true })
        #expect(navigator.listsPath == [.list(list), .taskDetail(Self.id)])

        navigator.closeTrashedPage(of: Self.id)
        navigator.select(.today)
        navigator.reopenTrashedPage(taskExists: { _ in true })
        #expect(navigator.listsPath == [.list(list)])
        #expect(navigator.todayPath.isEmpty)
    }

    @Test func swipeBackRequiresAPushedScreenAndNoSelection() throws {
        let stack = UINavigationController(rootViewController: UIViewController())
        stack.loadViewIfNeeded()
        let swipe = try #require(stack.interactivePopGestureRecognizer)
        #expect(swipe.delegate === stack)
        #expect(!stack.gestureRecognizerShouldBegin(swipe))
        stack.pushViewController(UIViewController(), animated: false)
        #expect(stack.gestureRecognizerShouldBegin(swipe))

        let token = UUID()
        SwipeBack.suspend(true, for: token)
        #expect(!stack.gestureRecognizerShouldBegin(swipe))
        SwipeBack.suspend(false, for: token)
        #expect(stack.gestureRecognizerShouldBegin(swipe))
    }

    @Test func nativeBackAtTheEdgeTakesPrecedenceOverRowPans() throws {
        let stack = UINavigationController(rootViewController: UIViewController())
        stack.loadViewIfNeeded()
        let back = try #require(stack.interactivePopGestureRecognizer)
        let row = UIPanGestureRecognizer()
        #expect(stack.gestureRecognizer(back, shouldBeRequiredToFailBy: row))
        #expect(!stack.gestureRecognizer(row, shouldBeRequiredToFailBy: back))
        #expect(!stack.gestureRecognizer(back, shouldBeRequiredToFailBy: UIScreenEdgePanGestureRecognizer()))
        #expect(!stack.gestureRecognizer(back, shouldBeRequiredToFailBy: UITapGestureRecognizer()))
    }

    // MARK: Links

    @Test func widgetLinksOpenTheirScreens() throws {
        let phone = try TestPhone(seeded: true)
        let links = phone.env.links
        let navigator = phone.navigator
        links.windowReady(true)

        navigator.plan.period = .month
        navigator.plan.filters = UpcomingFilters(flagged: true, offset: 2)
        #expect(links.receive(WidgetLink.thisWeek.url))
        #expect(navigator.visibleRoute == .upcoming && navigator.plan == .init())
        #expect(links.receive(WidgetLink.calendar.url))
        #expect(navigator.visibleRoute == .calendar)
        #expect(links.receive(WidgetLink.inbox.url))
        #expect(navigator.visibleRoute == .inbox)
        #expect(links.receive(WidgetLink.activity.url))
        #expect(navigator.visibleRoute == .activity)
        // The widget's Triage is the Inbox's, whichever pass was last on show.
        navigator.triageMode = .undated
        #expect(links.receive(WidgetLink.triage.url))
        #expect(navigator.cover == .triage && navigator.triageMode == .inbox)

        let kyoto = try #require(phone.list("Weekend in Kyoto"))
        #expect(links.receive(WidgetLink.list(kyoto.id).url))
        #expect(navigator.tab == .lists && navigator.listsPath == [.list(kyoto.id)])

        let task = try #require(phone.task("Book the ryokan"))
        #expect(links.receive(WidgetLink.task(task.id).url))
        #expect(navigator.listsPath == [.list(kyoto.id), .taskDetail(task.id)])

        #expect(links.receive(WidgetLink.capture(listID: kyoto.id).url))
        guard case let .capture(request) = navigator.sheet else { Issue.record("No capture sheet"); return }
        #expect(request.listID == kyoto.id)

        #expect(!links.receive(URL(string: "https://example.com")!))
    }

    @Test func linksWaitForTheWindow() throws {
        let phone = try TestPhone()
        phone.env.links.receive(WidgetLink.activity.url)
        #expect(phone.navigator.todayPath.isEmpty)
        phone.env.links.windowReady(true)
        #expect(phone.navigator.todayPath == [.activity])
    }

    @Test func aLinkToSomethingGoneSaysSo() throws {
        let phone = try TestPhone()
        phone.env.links.windowReady(true)
        phone.env.links.receive(WidgetLink.task(UUID()).url)
        #expect(phone.env.tray.message?.tone == .danger)
        #expect(phone.navigator.visibleRoute == .today)
    }

    @Test func itemLinksOpenInTheirLibrary() throws {
        let phone = try TestPhone(seeded: true)
        phone.env.links.windowReady(true)
        let task = try #require(phone.task("Draft Q3 OKRs"))
        let url = LocalLink(libraryID: try #require(phone.env.libraryID), target: .task(task.id)).url()
        #expect(phone.env.openLink(url))
        #expect(phone.navigator.topRoute == .taskDetail(task.id))

        // Another library's link, with iCloud off: refused, with the reason.
        let other = LocalLink(libraryID: UUID(), target: .task(task.id)).url()
        phone.navigator.open(.today)
        #expect(phone.env.openLink(other))
        #expect(phone.navigator.visibleRoute == .today)
        #expect(phone.env.tray.message?.text == LocalLinkError.wrongLibrary.errorDescription)
    }
}
