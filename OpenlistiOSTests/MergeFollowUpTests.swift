//
//  MergeFollowUpTests.swift
//  OpenlistiOSTests
//

import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

/// Where the iPad's sidebar layout and the iPhone's milestone 2 meet:
/// selection in the +'s place, the page's layers standing the keys down,
/// the held row's menu, Search beside the sidebar, and Today's deadlines.
@MainActor
struct MergeFollowUpTests {
    // MARK: Layers

    /// Each of the page's own layers, the lifted row's list picker too,
    /// has the keys and shortcuts stand back, and nothing else presents
    /// over one of them.
    @Test func everyLayerStandsTheKeysDown() {
        let id = UUID()
        let layers: [(String, (PhoneNavigator) -> Void)] = [
            ("the date sheet", { $0.dateSheet = DateSheetRequest(ids: [id]) }),
            ("Voice", { $0.voice = CaptureRequest() }),
            ("Search", { $0.search = SearchRequest() }),
            ("a lifted row", { $0.lift = PhoneLift(taskID: id, frame: .zero) }),
            ("the lifted row's list picker", { $0.liftMovesTaskID = id }),
        ]
        #expect(!PhoneNavigator().layerIsUp)
        for (name, raise) in layers {
            let navigator = PhoneNavigator()
            raise(navigator)
            #expect(navigator.layerIsUp, "\(name) is a layer")
        }
    }

    /// Voice, Search and the date sheet open only over the page: not over
    /// the date sheet, Voice or the lifted row's list picker, which present
    /// from the root as they do.
    @Test func nothingPresentsOverAPresentedLayer() {
        let id = UUID()
        let presented: [(String, (PhoneNavigator) -> Void)] = [
            ("the date sheet", { $0.dateSheet = DateSheetRequest(ids: [id]) }),
            ("Voice", { $0.voice = CaptureRequest() }),
            ("the list picker", { $0.liftMovesTaskID = id }),
        ]
        for (name, raise) in presented {
            let navigator = PhoneNavigator()
            raise(navigator)
            let dateSheet = navigator.dateSheet, voice = navigator.voice
            navigator.openSearch()
            #expect(navigator.search == nil, "No Search over \(name)")
            navigator.openVoice(CaptureRequest())
            #expect(navigator.voice?.id == voice?.id, "No Voice over \(name)")
            navigator.openDateSheet([UUID()])
            #expect(navigator.dateSheet?.id == dateSheet?.id, "No date sheet over \(name)")
        }
        let free = PhoneNavigator()
        free.openDateSheet([id])
        #expect(free.dateSheet?.ids == [id])
    }

    /// A sheet asked for while the list picker is up waits for it to go,
    /// as it does for any presented layer.
    @Test func aSheetWaitsForTheListPicker() async {
        let navigator = PhoneNavigator()
        navigator.liftMovesTaskID = UUID()
        navigator.open(.settings)
        #expect(navigator.liftMovesTaskID == nil)
        #expect(navigator.sheet == nil, "Not in the same frame as the picker going")
        await navigator.waitingModalPresented()
        #expect(navigator.sheet == .settings)
    }

    // MARK: Search beside the sidebar

    /// Beside the iPad's sidebar, which has Search of its own, the ⋯ menus'
    /// Search and the pull-down open the sidebar's Find page; the phone
    /// pulls its Search down over the page.
    @Test func searchBesideTheSidebarIsItsFindPage() {
        let phone = PhoneNavigator()
        phone.layoutChanged(usesSidebar: false)
        phone.openSearch(query: "tour")
        #expect(phone.search?.query == "tour")
        #expect(phone.path(for: phone.tab).isEmpty)

        let pad = PhoneNavigator()
        pad.layoutChanged(usesSidebar: true)
        pad.lift = PhoneLift(taskID: UUID(), frame: .zero)
        pad.openSearch(query: "tour")
        #expect(pad.search == nil)
        #expect(pad.lift == nil)
        #expect(pad.tab == .lists && pad.listsPath == [.find("tour")])
        pad.openSearch(filter: .done)
        #expect(pad.listsPath == [.find("done")])
        #expect(PhoneNavigator.findQuery("tour", filter: .done) == "tour done")
        #expect(PhoneNavigator.findQuery("tour", filter: .notes) == "tour")
    }

    // MARK: Selection on the iPad

    /// The + gives a page's selection its place, as the dock does on a
    /// phone, and comes back as it ends; a task's page with the whole
    /// column has it away either way.
    @Test func thePlusGoesWhileAPageSelects() {
        let navigator = PhoneNavigator()
        navigator.layoutChanged(usesSidebar: true)
        #expect(PadPlus.isShown(navigator, selecting: false))
        #expect(!PadPlus.isShown(navigator, selecting: true))
        navigator.open(.taskDetail(UUID()))
        #expect(!PadPlus.isShown(navigator, selecting: false), "A task's page has the whole column")
        navigator.taskColumnChanged(fits: true)
        navigator.pop()
        navigator.open(.list(UUID()))
        navigator.open(.taskDetail(UUID()))
        #expect(navigator.showsTaskColumn)
        #expect(PadPlus.isShown(navigator, selecting: false), "Beside a task column, the page's")
        #expect(!PadPlus.isShown(navigator, selecting: true))
        // The dock and Task detail's bar are the navigator's; selection is
        // the shell's to add.
        #expect(!navigator.showsScreenBar || navigator.topRoute?.taskID != nil)
    }

    /// The select bar sits over the main column with its foot level with
    /// the +'s, and the tray 12 pt above it, centred over the page as the
    /// bar is; else the tray keeps clear of the + or a task's bar.
    @Test func theTrayRisesAboveTheSelectBar() {
        #expect(PadLayout.selectBarBottom == PadLayout.plusBottom)
        let selecting = PadLayout.trayPlace(selectBar: true, screenBar: nil, column: nil)
        #expect(selecting.bottom == PadLayout.plusBottom + OLMetrics.dockHeight + 12)
        #expect(selecting.trailing == 0)
        let beside = PadLayout.trayPlace(selectBar: true, screenBar: nil, column: 420)
        #expect(beside.trailing == 421, "Over the page beside a task column")
        let plain = PadLayout.trayPlace(selectBar: false, screenBar: nil, column: nil)
        #expect(plain == (PadLayout.plusTrailing + PadLayout.plusSize, PadLayout.plusBottom - 4))
        let column = PadLayout.trayPlace(selectBar: false, screenBar: nil, column: 420)
        #expect(column.trailing == 421 - PadLayout.margin + PadLayout.plusTrailing + PadLayout.plusSize)
        #expect(PadLayout.trayPlace(selectBar: false, screenBar: 90, column: nil).bottom == 90)
    }

    /// The iPad's row (drag, keys, system menu) takes over from the phone's
    /// lift only on a page of the sidebar's main column with its keys.
    @Test func theIPadsRowAppliesOnlyInTheMainColumn() {
        let keys = PadKeys()
        #expect(PadTaskRow.applies(keys: keys, padPages: ["screen.today"]))
        #expect(!PadTaskRow.applies(keys: nil, padPages: ["screen.today"]), "The phone has no keys")
        #expect(!PadTaskRow.applies(keys: keys, padPages: []), "A task column's or a sheet's page")
    }

    /// A held row drags alone; while its page selects, it drags the
    /// selection, picked into it if it can be.
    @Test func aHeldRowDragsTheSelection() throws {
        let phone = try TestPhone(seeded: true)
        let selection = phone.env.selection
        let piranesi = try #require(phone.task("Start Piranesi"))
        let tap = try #require(phone.task("Fix the dripping bathroom tap"))
        let scope = PhoneRoute.today.screenIdentifier
        #expect(PadTaskRow.dragged(piranesi, selection: selection, scope: scope, isClosing: false) == [piranesi.id])
        selection.begin(in: scope, with: tap.id)
        #expect(PadTaskRow.dragged(tap, selection: selection, scope: scope, isClosing: false) == [tap.id])
        #expect(PadTaskRow.dragged(piranesi, selection: selection, scope: scope, isClosing: false) == [tap.id, piranesi.id])
        #expect(selection.ids == [tap.id, piranesi.id], "Picked as it's lifted")
        #expect(PadTaskRow.dragged(piranesi, selection: selection, scope: "screen.list.other", isClosing: false) == [piranesi.id],
                "Another page's selection isn't this row's")
        let standup = try #require(phone.task("Standup notes"))
        #expect(PadTaskRow.dragged(standup, selection: selection, scope: scope, isClosing: false) == [standup.id],
                "A done row, which can't be picked, drags only itself")
        #expect(PadTaskRow.dragged(tap, selection: selection, scope: scope, isClosing: true) == [tap.id],
                "So does one dwelling")
        #expect(selection.ids == [tap.id, piranesi.id])
    }

    /// The key catcher looks at its window every second only while the
    /// window is key and its scene in the foreground and active.
    @Test func theCatcherRestsWhileItsSceneIsInactive() {
        #expect(PadKeyCatcherView.keepsLooking(isKey: true, sceneIsInactive: false))
        #expect(!PadKeyCatcherView.keepsLooking(isKey: true, sceneIsInactive: true))
        #expect(!PadKeyCatcherView.keepsLooking(isKey: false, sceneIsInactive: false))
    }

    // MARK: Rows

    /// A search result ticked is done at once, with the tray's Undo, as it
    /// has no countdown to dwell on; one already dwelling is taken back.
    @Test func aSearchResultTicksAtOnce() throws {
        let phone = try TestPhone(seeded: true)
        let actions = phone.env.actions
        let piranesi = try #require(phone.task("Start Piranesi"))
        SearchScreen.tick(piranesi, closing: false, actions: actions)
        #expect(piranesi.isCompleted)
        #expect(!actions.isClosing(piranesi.id))
        #expect(phone.env.tray.message?.actionTitle == "Undo")
        phone.env.tray.performAction()
        #expect(!piranesi.isCompleted, "Undo opens it again")

        let tap = try #require(phone.task("Fix the dripping bathroom tap"))
        actions.complete([tap])
        #expect(actions.isClosing(tap.id))
        SearchScreen.tick(tap, closing: true, actions: actions)
        #expect(!actions.isClosing(tap.id) && !tap.isCompleted, "A dwelling tick is taken back")
    }

    /// The held row's menu, on the phone's lift and the iPad's system menu
    /// alike: Today, Tonight, Tomorrow and More, the task's own day on;
    /// each day moves it, More opens the date sheet.
    @Test func theHeldRowsMenuIsOneSetOfActions() throws {
        let phone = try TestPhone(seeded: true)
        let env = phone.env
        let calendar = env.settings.calendar
        let piranesi = try #require(phone.task("Start Piranesi"))
        let actions = PhoneTaskQuickActions(task: piranesi, env: env)
        #expect(actions.days.map(\.label) == ["Today", "Tonight", "Tomorrow", "More dates"])
        #expect(actions.days.map(\.name) == ["Today", "Tonight", "Tmrw", "More"])
        actions.choose(.tomorrow)
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: env.now)))
        #expect(piranesi.dueDate.map { calendar.isDate($0, inSameDayAs: tomorrow) } == true)
        #expect(actions.days.filter(\.isOn).map(\.kind) == [.tomorrow])
        actions.choose(.tonight)
        #expect(piranesi.isEvening)
        #expect(actions.days.filter(\.isOn).map(\.kind) == [.tonight])
        actions.choose(.more)
        #expect(env.navigator.dateSheet?.ids == [piranesi.id])
        env.navigator.dateSheet = nil

        #expect(actions.flagTitle == (piranesi.isFlagged ? "Unflag" : "Flag"))
        let flagged = piranesi.isFlagged
        actions.toggleFlag()
        #expect(piranesi.isFlagged == !flagged)
        actions.moveToList()
        #expect(env.navigator.liftMovesTaskID == piranesi.id)
        #expect(actions.canCopyLink)
        #expect(actions.trash())
        #expect(piranesi.trashID != nil)
    }

    /// Beside the iPad's sidebar a deadline reads as the Mac's does, "Due
    /// today"; the phone's row says "Today" by its flag.
    @Test func theIPadSpellsADeadline() throws {
        let phone = try TestPhone(seeded: true)
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let tour = try #require(phone.task("Reserve the Nishiki market tour"))
        let pad = try #require(PhoneTaskRow.trailing(for: tour, context: .today, spellsDeadline: true, now: now, calendar: calendar))
        #expect(pad.symbol == "flag" && pad.tone == .deadline && pad.text == "Due today")
        #expect(pad.accessibilityLabel == "Due today")
        let phoneRow = try #require(PhoneTaskRow.trailing(for: tour, context: .today, now: now, calendar: calendar))
        #expect(phoneRow.text == "Today" && phoneRow.accessibilityLabel == "Deadline Today")
    }

    /// The + says only what it does: the iPad's listens but doesn't drag.
    @Test func thePlusHintSaysWhatItDoes() {
        #expect(!OLCaptureButton.hint(says: true, drags: false).contains("drag"))
        #expect(OLCaptureButton.hint(says: true, drags: true).contains("drag"))
        #expect(!OLCaptureButton.hint(says: false, drags: false).contains("hold"))
    }

    // MARK: From the iPhone's interaction pass

    /// Voice's toast counts the note with the steps.
    @Test func voicesToastCountsTheNote() {
        #expect(SpokenOutline.addedText(tasks: 1, steps: 3, notes: 1, place: "Inbox") == "Added a task, 3 steps and a note to Inbox")
        #expect(SpokenOutline.addedText(tasks: 1, steps: 2, notes: 0, place: "Inbox") == "Added a task and 2 steps to Inbox")
        #expect(SpokenOutline.addedText(tasks: 1, steps: 0, notes: 1, place: "Reading") == "Added a task and a note to Reading")
        #expect(SpokenOutline.addedText(tasks: 1, steps: 0, notes: 0, place: "Inbox") == "Added to Inbox")
        #expect(SpokenOutline.addedText(tasks: 2, steps: 1, notes: 2, place: "Inbox") == "Added 2 tasks, a step and 2 notes")
        #expect(SpokenOutline.addedText(tasks: 2, steps: 0, notes: 0, place: "Inbox") == "Added 2 tasks")
    }

    /// When Voice can't listen it says so plainly, never the system's
    /// words, and offers Try again only where listening again could help.
    @Test func voiceSaysPlainlyWhenItCantListen() {
        let raw = "No available audio format among modules or model not installed"
        let words = VoiceCaptureScreen.failureWords(.failed(raw))
        #expect(!words.contains(raw) && !words.contains("Voice capture stopped"))
        #expect(VoiceCaptureScreen.canRetry(.failed(raw)) && VoiceCaptureScreen.canRetry(.nothingHeard))
        #expect(!VoiceCaptureScreen.canRetry(.microphoneDenied) && !VoiceCaptureScreen.canRetry(.noMicrophone))
    }

    /// Pull-down search opens at a pull a finger makes easily, and putting
    /// a lifted row down takes the panel's spring, a short fade under
    /// Reduce Motion.
    @Test func pullAndPutDownTimings() {
        #expect(PullToSearch.threshold == 48)
        #expect(PhoneLiftOverlay.leaveMilliseconds(reduceMotion: false) <= 350)
        #expect(PhoneLiftOverlay.leaveMilliseconds(reduceMotion: true) <= 200)
    }

    /// Keep all on a new list's suggested steps, an editor's edit through
    /// `perform`, is saved at once, not left to an autosave the app may be
    /// ended before; its Undo is saved too.
    @Test func anEditorEditThroughPerformIsSaved() throws {
        let phone = try TestPhone(seeded: true)
        let store = phone.store
        let list = store.createList(title: "Lisbon trip")
        store.save()
        let before = try phone.savedTaskCount()
        let added = phone.env.actions.perform("Added 2 tasks") { changes in
            store.undoableEditorEdit(in: list.id, name: "Add Tasks", undoManager: changes) {
                for step in ["Book flights", "Find a place in Alfama"] {
                    let block = store.appendBlock(kind: .task, text: "", to: DocumentContext(listID: list.id))
                    store.setPlainText(block, step)
                }
            }
            return true
        }
        #expect(added)
        #expect(try phone.savedTaskCount() == before + 2, "Saved as it's made")
        phone.env.tray.performAction()
        #expect(try phone.savedTaskCount() == before, "Undo is saved too")
    }

    /// Search's Open filter with nothing typed is every task across the
    /// lists, past the 60 a search shows, in Find's order (by day, then the
    /// lists' order); All waits for words.
    @Test func searchsOpenFilterIsEveryTask() throws {
        let phone = try TestPhone(seeded: true)
        let store = phone.store
        let list = store.createList(title: "Many")
        for index in 0..<70 {
            let task = store.appendBlock(kind: .task, text: "Step \(index)", to: DocumentContext(listID: list.id))
            if index == 69 { task.dueDate = phone.env.now }
        }
        store.save()
        let library = try library(phone)
        let blocks = try blocks(phone)
        let open = SearchResults(blocks: blocks, query: "", filter: .open, library: library,
                                 now: phone.env.now, calendar: phone.env.settings.calendar)
        #expect(open.items.count > SearchResults.limit)
        #expect(open.items.count == library.open.count)
        #expect(open.items.allSatisfy { $0.kind == .open })
        let steps = open.items.map(\.title).filter { $0.hasPrefix("Step ") }
        #expect(steps.first == "Step 69", "A dated one ahead of the undated")
        #expect(Array(steps.dropFirst().prefix(3)) == ["Step 0", "Step 1", "Step 2"], "The undated in the list's order")
        #expect(SearchResults(blocks: blocks, query: "", filter: .all, library: library).items.isEmpty)
    }

    /// A label's name, bare or as "#travel", finds the tasks that wear it.
    @Test func searchFindsTasksByLabel() throws {
        let phone = try TestPhone(seeded: true)
        let library = try library(phone)
        let blocks = try blocks(phone)
        let travel = try #require(library.labels.first { $0.name == "travel" })
        let wearing = Set(library.tasks.filter { $0.labelIDs.contains(travel.id) && !$0.isCompleted }.map(\.id))
        #expect(!wearing.isEmpty)
        for query in ["#travel", "travel", "#tra"] {
            let found = SearchResults(blocks: blocks, query: query, filter: .open, library: library)
            #expect(wearing.isSubset(of: Set(found.items.map(\.id))), "\(query) finds every open task labelled travel")
        }
        // A row found by its label alone says which.
        let found = SearchResults(blocks: blocks, query: "#travel", filter: .open, library: library)
        let byLabelOnly = found.items.filter { !$0.title.localizedCaseInsensitiveContains("travel") }
        #expect(!byLabelOnly.isEmpty && byLabelOnly.allSatisfy { $0.meta?.contains("#travel") == true })
        // Bare, a word matches a label only whole: "a", "in", "tra" name none.
        for bare in ["a", "in", "tra", "rave"] {
            #expect(SearchResults.labels(matching: bare, in: library.labels).isEmpty, "\(bare) names no label")
        }
        let deepWork = TaskLabel(name: "deep work")
        #expect(SearchResults.labels(matching: "#deep-work", in: [deepWork]).map(\.name) == ["deep work"],
                "Spaces and hyphens aside")
        #expect(SearchResults.labels(matching: "#deepwork", in: [deepWork]).map(\.name) == ["deep work"])
        #expect(SearchResults.labels(matching: "work", in: [deepWork]).map(\.name) == ["deep work"], "A whole word of it")
        #expect(SearchResults.labels(matching: "wor", in: [deepWork]).isEmpty)
        #expect(SearchResults.labels(matching: "#", in: library.labels).isEmpty)
    }

    /// Find's Open chip, chip only: on its own every open task (the iPad's
    /// way to all of them); Open and Done each turn the other off, however
    /// they're turned on; archived lists show only for Done alone, nothing
    /// typed.
    @Test func findsOpenChipAndArchivedLists() throws {
        let phone = try TestPhone(seeded: true)
        let library = try library(phone)
        let pool = library.tasksInOutlineOrder(blocks: try blocks(phone))
        let open = FindScreen.results(for: "", language: library.findQuery, pool: pool, now: phone.env.now,
                                      calendar: phone.env.settings.calendar, onlyOpen: true)
        #expect(open.count == library.open.count && open.allSatisfy { !$0.isCompleted })
        // The word "open" is a search, not the chip.
        #expect(!FindScreen.filters.contains("open"))
        var state = FindScreen.setting(.open, on: true, filters: ["done", "today"], onlyOpen: false)
        #expect(state.onlyOpen && state.filters == ["today"], "Open turns Done off")
        state = FindScreen.setting(.filter("done"), on: true, filters: state.filters, onlyOpen: state.onlyOpen)
        #expect(!state.onlyOpen && state.filters == ["today", "done"], "Done turns Open off")
        state = FindScreen.setting(.filter("today"), on: false, filters: state.filters, onlyOpen: true)
        #expect(state.onlyOpen && state.filters == ["done"], "Another chip leaves Open alone")
        state = FindScreen.setting(.open, on: false, filters: ["done"], onlyOpen: true)
        #expect(!state.onlyOpen && state.filters == ["done"])
        #expect(FindScreen.showsArchivedLists(tokens: [], filters: ["done"], text: ""))
        #expect(!FindScreen.showsArchivedLists(tokens: [], filters: ["done"], text: "tap"))
        #expect(!FindScreen.showsArchivedLists(tokens: ["#travel"], filters: ["done"], text: ""))
        #expect(!FindScreen.showsArchivedLists(tokens: [], filters: ["done", "today"], text: ""))
    }

    private func library(_ phone: TestPhone) throws -> NextLibrary {
        NextLibrary(lists: phone.store.allLists(includeArchived: true), sections: phone.store.allSections(),
                    labels: phone.store.allLabels(), tasks: try blocks(phone).filter(\.isTask))
    }

    private func blocks(_ phone: TestPhone) throws -> [Block] {
        try phone.container.mainContext.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil }))
    }

    // MARK: Today

    /// A task whose deadline is today stays on Today moved to tomorrow, as
    /// the artboards' "Due today" rows: on the phone's and iPad's Today, its
    /// ring and the widgets' Today alike.
    @Test func aDeadlineKeepsItsTaskOnToday() throws {
        let phone = try TestPhone(seeded: true)
        let env = phone.env
        let calendar = env.settings.calendar
        let tour = try #require(phone.task("Reserve the Nishiki market tour"))
        let publisher = WidgetSnapshotPublisher(store: phone.store, sources: .live(
            calendar: env.calendar, settings: env.settings, libraryID: env.libraryID, isAppActive: { true }))
        func widgetsOpen() -> Int {
            let snapshot = publisher.buildSnapshot(now: env.now)
            return snapshot.overdueCount + snapshot.dueTodayCount + snapshot.plannedTodayCount
        }
        let before = TodayAgenda(tasks: try library(phone).tasks, now: env.now, calendar: calendar).progress
        let widgetsBefore = widgetsOpen()
        env.actions.setWhen([tour], to: .tomorrow(now: env.now, calendar: calendar))
        let library = try library(phone)
        let agenda = TodayAgenda(tasks: library.tasks, now: env.now, calendar: calendar, order: .schedule)
        #expect(agenda.planned.contains { $0.id == tour.id })
        #expect(!agenda.overdue.contains { $0.id == tour.id })
        #expect(TodayTasks(tasks: library.tasks, now: env.now, calendar: calendar).main.contains { $0.id == tour.id })
        // Still counted: the ring's total, the badge and the widgets' ring
        // don't drop it.
        #expect(agenda.progress == before, "The ring counts it as it did")
        #expect(PhoneBadge.count(.today, env: env, library: library) == before.total - before.done)
        #expect(widgetsOpen() == widgetsBefore, "The widgets count it as they did, as planned now, not late")
    }

    /// Today's ring, the badge and the widgets count what Today shows and
    /// nothing else (no task that's only flagged): finish every task Today
    /// shows and the ring is full, the badge clear.
    @Test func finishingWhatTodayShowsFillsTheRingAndClearsTheBadge() throws {
        let phone = try TestPhone(seeded: true)
        let env = phone.env
        let calendar = env.settings.calendar
        let agenda = TodayAgenda(tasks: try library(phone).tasks, now: env.now, calendar: calendar)
        #expect(!agenda.starred.isEmpty, "The fixture has tasks only flagged, which Today doesn't show")
        env.actions.complete(agenda.overdue + agenda.due + agenda.tonight + agenda.planned, settleNow: true)
        let library = try library(phone)
        let after = TodayAgenda(tasks: library.tasks, now: env.now, calendar: calendar)
        #expect(after.isClear)
        #expect(after.progress.done == after.progress.total && after.progress.total > 0, "The ring is full")
        #expect(PhoneBadge.count(.today, env: env, library: library) == 0, "The badge is clear")
        let publisher = WidgetSnapshotPublisher(store: phone.store, sources: .live(
            calendar: env.calendar, settings: env.settings, libraryID: env.libraryID, isAppActive: { true }))
        let snapshot = publisher.buildSnapshot(now: env.now)
        #expect(snapshot.overdueCount + snapshot.dueTodayCount + snapshot.plannedTodayCount == 0, "The widgets' ring too")
    }

    /// Beside the iPad's sidebar, Today keeps what's done today struck
    /// through where it was, in the day's run or Tonight, and what was done
    /// that was never the day's after the run; nothing's left to a fold.
    @Test func theIPadsTodayKeepsDoneTasksInPlace() throws {
        let phone = try TestPhone(seeded: true)
        let env = phone.env
        let calendar = env.settings.calendar
        let now = env.now
        let day = calendar.startOfDay(for: now)
        let tap = try #require(phone.task("Fix the dripping bathroom tap"))
        env.actions.complete([tap], settleNow: true)
        let blocks = try phone.container.mainContext.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.trashID == nil }))
        let library = NextLibrary(lists: phone.store.allLists(includeArchived: true), sections: phone.store.allSections(),
                                  labels: phone.store.allLabels(), tasks: blocks.filter(\.isTask))
        let outline: [BlockRow] = library.taskRowsInOutlineOrder(blocks: blocks)
        let tasks: [Block] = outline.map { $0.block }
        let agenda = TodayAgenda(tasks: tasks, on: day, now: now, calendar: calendar,
                                 closing: env.actions.closing, order: .schedule)
        let open: [UUID] = (agenda.overdue + agenda.due + agenda.planned).map { $0.id }
        #expect(!open.contains(tap.id))
        let run = TodayScreen.doneInPlace(outline: outline, agenda: agenda, day: day, now: now, calendar: calendar,
                                          closing: env.actions.closing, slots: [:], excluding: nil, waiting: [])
        let ids: [UUID] = run.main.map { $0.id }
        // Where it was: among the late ones, after Reserve the tour.
        let tour = try #require(phone.task("Reserve the Nishiki market tour"))
        let tapIndex = try #require(ids.firstIndex(of: tap.id))
        let tourIndex = try #require(ids.firstIndex(of: tour.id))
        #expect(tapIndex == tourIndex + 1)
        // Every open row is still there, in its order.
        #expect(ids.filter { open.contains($0) } == open)
        // Every other task done today is on the page too, once, with no
        // Done today fold to hold them.
        let done: [UUID] = agenda.doneToday.map { $0.id }.filter { $0 != tap.id }
        #expect(!done.isEmpty && Set(done).isSubset(of: Set(ids)))
        #expect(Set(ids).count == ids.count)
    }
}
