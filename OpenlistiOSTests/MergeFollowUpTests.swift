//
//  MergeFollowUpTests.swift
//  OpenlistiOSTests
//

import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import OpenlistiOS

/// Where the iPad's sidebar layout and the iPhone's interactions meet:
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

    /// A held row lifts only over the page: not under a sheet, a cover, the
    /// date sheet, Voice, the lift's list picker or Search, where it
    /// couldn't be seen or put down.
    @Test func aRowLiftsOnlyOverThePage() {
        let id = UUID()
        #expect(PhoneNavigator().canLift)
        let over: [(String, (PhoneNavigator) -> Void)] = [
            ("a sheet", { $0.sheet = .settings }),
            ("a cover", { $0.cover = .working }),
            ("the date sheet", { $0.dateSheet = DateSheetRequest(ids: [id]) }),
            ("Voice", { $0.voice = CaptureRequest() }),
            ("the list picker", { $0.liftMovesTaskID = id }),
            ("Search", { $0.search = SearchRequest() }),
        ]
        for (name, raise) in over {
            let navigator = PhoneNavigator()
            raise(navigator)
            #expect(!navigator.canLift, "No lift under \(name)")
        }
    }

    /// Landing on Find from Settings › Labels closes Settings, its stack
    /// too, and each landing, the same label again included, says so, for
    /// the Find page on that query to start over.
    @Test func landingOnFindLeavesSettingsAtItsRootAndStartsFindOver() {
        let navigator = PhoneNavigator()
        navigator.sheet = .settings
        navigator.settingsPath = [.activity]
        navigator.show(.find("#travel"))
        #expect(navigator.sheet == nil && navigator.settingsPath.isEmpty, "Settings opens at its root next time")
        let first = navigator.findArrival
        #expect(first.query == "#travel")
        navigator.sheet = .settings
        navigator.show(.find("#travel"))
        #expect(navigator.findArrival.query == "#travel" && navigator.findArrival != first, "The same label again")
        navigator.settingsPath = [.activity]
        navigator.dismissModals()
        #expect(navigator.settingsPath.isEmpty)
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
    }

    /// The select bar sits over the main column with its foot level with
    /// the +'s, and the tray 12 pt above it, centred over the page as the
    /// bar is; else the tray keeps clear of the + or a task's bar.
    @Test func theTrayRisesAboveTheSelectBar() {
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

    @Test func aShortPullOpensSearch() {
        #expect(PullToSearch.threshold == 48)
    }

    @Test func aLiftActsOnlyOnceAfterItsOwnDismissal() {
        let navigator = PhoneNavigator()
        let first = PhoneLift(taskID: UUID(), frame: .zero)
        var actions = 0
        navigator.lift = first
        navigator.finishLift(first.id) { actions += 1 }
        #expect(navigator.lift == first && actions == 0)
        navigator.lift?.isLeaving = true
        navigator.lift = nil
        navigator.finishLift(first.id) { actions += 1 }
        #expect(actions == 0)

        let next = PhoneLift(taskID: first.taskID, frame: .zero, isLeaving: true)
        navigator.lift = next
        navigator.finishLift(first.id) { actions += 1 }
        #expect(navigator.lift == next && actions == 0)
        navigator.finishLift(next.id) {
            #expect(navigator.lift == nil)
            actions += 1
        }
        navigator.finishLift(next.id) { actions += 1 }
        #expect(actions == 1)
    }

    /// Keep all on a new list's suggested steps, an editor's edit through
    /// `perform`, is saved at once, not left to an autosave the app may be
    /// ended before; its Undo is saved too.
    @Test func anEditorEditThroughPerformIsSaved() throws {
        let phone = try TestPhone(seeded: true)
        let store = phone.store
        let list = store.createList(title: "Vienna trip")
        store.save()
        let before = try phone.savedTaskCount()
        let added = phone.env.actions.perform("Added 2 tasks") { changes in
            store.undoableEditorEdit(in: list.id, name: "Add Tasks", undoManager: changes) {
                for step in ["Book flights", "Find a place in Neubau"] {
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
    /// lists, past the former limit of 60, in Find's order (by day, then the
    /// lists' order).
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
        #expect(open.items.count > 60)
        let typed = SearchResults(blocks: blocks, query: "Step ", filter: .all, library: library)
        #expect(typed.items.filter { $0.block.listID == list.id }.count == 70)
        #expect(open.items.count == library.open.count)
        #expect(open.items.allSatisfy { $0.kind == .open })
        let steps = open.items.map(\.title).filter { $0.hasPrefix("Step ") }
        #expect(steps.first == "Step 69", "A dated one ahead of the undated")
        #expect(Array(steps.dropFirst().prefix(3)) == ["Step 0", "Step 1", "Step 2"], "The undated in the list's order")
    }

    @Test func searchShowsTheMatchingPassageOfLongNotes() throws {
        let phone = try TestPhone(seeded: true)
        let store = phone.store
        let list = store.createList(title: "Long notes")
        let document = DocumentContext(listID: list.id)
        let text = String(repeating: "A long introduction. ", count: 30) + "The café has a garden."
        let note = store.appendBlock(kind: .paragraph, text: text, to: document)
        let task = store.appendBlock(kind: .task, text: "Book the table", to: document)
        task.note = text
        store.save()
        let library = try library(phone)
        let blocks = try blocks(phone)
        let all = SearchResults(blocks: blocks, query: "cafe", filter: .all, library: library)
        #expect(all.items.first { $0.id == note.id }?.title.contains("café") == true)
        #expect(all.items.first { $0.id == task.id }?.snippet?.contains("café") == true)
        #expect(SearchResults(blocks: blocks, query: "", filter: .notes, library: library).items.contains { $0.id == note.id })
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
        // Bare words joined any way name the label whose words they are, in
        // a row; accents, case and width aside, as every match.
        for bare in ["deep-work", "deep_work", "Deep Work", "deep  work"] {
            #expect(SearchResults.labels(matching: bare, in: [deepWork]).map(\.name) == ["deep work"], "\(bare)")
        }
        #expect(SearchResults.labels(matching: "work deep", in: [deepWork]).isEmpty, "In their order")
        #expect(SearchResults.labels(matching: "deep-wor", in: [deepWork]).isEmpty, "Whole words")
        let cafe = TaskLabel(name: "café")
        for typed in ["cafe", "#cafe", "CAFÉ", "#Caf"] {
            #expect(SearchResults.labels(matching: typed, in: [cafe]).map(\.name) == ["café"], "\(typed) finds café")
        }
        #expect(SearchResults.labels(matching: "café", in: [TaskLabel(name: "Cafe run")]).map(\.name) == ["Cafe run"])
    }

    /// Search's order of the lists is worked out when first asked for, even
    /// for an empty library, and kept, keystroke after keystroke, while the
    /// outline is as it was; a reorder of the same tasks, saved or not, is
    /// seen the next time `places` is asked, with nothing else told.
    @Test func searchsOrderFollowsAReorder() throws {
        let phone = try TestPhone(seeded: true)
        let store = phone.store
        let list = store.createList(title: "Order")
        let first = store.appendBlock(kind: .task, text: "Alpha", to: DocumentContext(listID: list.id))
        let second = store.appendBlock(kind: .task, text: "Beta", to: DocumentContext(listID: list.id))
        store.save()
        let order = SearchOrder()
        #expect(!order.isWorkedOut)
        var places = order.places(library: try library(phone), blocks: try blocks(phone))
        #expect(order.isWorkedOut && order.workings == 1)
        #expect((places[first.id] ?? .max) < (places[second.id] ?? .max))
        // Keystrokes over the same outline: worked out once.
        for _ in 0..<3 { places = order.places(library: try library(phone), blocks: try blocks(phone)) }
        #expect(order.workings == 1, "Kept while nothing moves")
        // The same tasks, reordered and not saved: seen at once.
        first.sortIndex = second.sortIndex + 1
        places = order.places(library: try library(phone), blocks: try blocks(phone))
        #expect((places[second.id] ?? .max) < (places[first.id] ?? .max), "A reorder is seen")
        #expect(order.workings == 2)
        // Reparented, too.
        second.parentID = first.id
        _ = order.places(library: try library(phone), blocks: try blocks(phone))
        #expect(order.workings == 3)
        second.parentID = nil
        _ = order.places(library: try library(phone), blocks: try blocks(phone))
        // The list sorted another way, and then what it sorts by.
        list.sorting = .alphabetical
        places = order.places(library: try library(phone), blocks: try blocks(phone))
        #expect(order.workings == 5, "A new sorting")
        #expect((places[first.id] ?? .max) < (places[second.id] ?? .max), "Alpha before Beta, by their words")
        first.text = "Zeta"
        places = order.places(library: try library(phone), blocks: try blocks(phone))
        #expect(order.workings == 6, "Words a sorted list reads")
        #expect((places[second.id] ?? .max) < (places[first.id] ?? .max), "Beta before Zeta")
        list.sorting = .flaggedFirst
        _ = order.places(library: try library(phone), blocks: try blocks(phone))
        first.isFlagged = true
        places = order.places(library: try library(phone), blocks: try blocks(phone))
        #expect(order.workings == 8, "A flag a sorted list reads")
        #expect((places[first.id] ?? .max) < (places[second.id] ?? .max), "The flagged one first")
        // An empty library is worked out once, and kept.
        let empty = SearchOrder()
        let none = NextLibrary(lists: [], sections: [], labels: [], tasks: [])
        #expect(empty.places(library: none, blocks: []).isEmpty && empty.isWorkedOut)
        _ = empty.places(library: none, blocks: [])
        #expect(empty.workings == 1)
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
        state = FindScreen.setting(.filter("today"), on: false, filters: ["today"], onlyOpen: true)
        #expect(state.onlyOpen && state.filters.isEmpty, "Another chip leaves Open alone")
        state = FindScreen.setting(.filter("flagged"), on: true, filters: [], onlyOpen: true)
        #expect(state.onlyOpen && state.filters == ["flagged"])
        state = FindScreen.setting(.open, on: false, filters: ["flagged"], onlyOpen: true)
        #expect(!state.onlyOpen && state.filters == ["flagged"])
        #expect(FindScreen.showsArchivedLists(tokens: [], filters: ["done"], text: ""))
        #expect(!FindScreen.showsArchivedLists(tokens: [], filters: ["done"], text: "tap"))
        #expect(!FindScreen.showsArchivedLists(tokens: ["#travel"], filters: ["done"], text: ""))
        #expect(!FindScreen.showsArchivedLists(tokens: [], filters: ["done", "today"], text: ""))
    }

    /// Open and a typed "done": the word wins, through Open and Done's rule,
    /// whether a space has made it a chip or not; said twice, by the chip
    /// and the text, it's still the done tasks only; No results offers no
    /// done tasks to a query that has them; and the Done chip, however it's
    /// set, takes a "done" left in the text out.
    @Test func findsOpenGivesWayToDone() throws {
        let phone = try TestPhone(seeded: true)
        let library = try library(phone)
        let language = library.findQuery
        let pool = library.tasksInOutlineOrder(blocks: try blocks(phone))
        let now = phone.env.now, calendar = phone.env.settings.calendar
        let doneTasks = pool.filter(\.isCompleted)
        #expect(!doneTasks.isEmpty)
        func results(_ query: String, onlyOpen: Bool = false) -> [Block] {
            FindScreen.results(for: query, language: language, pool: pool, now: now, calendar: calendar, onlyOpen: onlyOpen)
        }
        #expect(FindScreen.asksForDone("done", language: language) && FindScreen.asksForDone("tap Done ", language: language))
        #expect(!FindScreen.asksForDone("doneness", language: language))
        // Typed with Open on, not yet a chip: the done tasks, not nothing.
        #expect(Set(results("done", onlyOpen: true).map(\.id)) == Set(doneTasks.map(\.id)))
        // A chip and the word: still the done tasks only.
        #expect(results("done done").allSatisfy(\.isCompleted) && results("done done").count == doneTasks.count)
        // No results offers none to a query that asks for them already.
        for query in ["done", "done done", "zzqx done"] {
            #expect(FindScreen.doneLeftOut(by: query, language: language, pool: pool, now: now, calendar: calendar) == 0,
                    "\(query)")
        }
        // Done's chip and Open's take a "done" still in the text out.
        var state = FindScreen.setting(.filter("done"), on: true, filters: [], onlyOpen: false, text: "done")
        #expect(state.text.isEmpty && state.filters == ["done"])
        state = FindScreen.setting(.open, on: true, filters: [], onlyOpen: false, text: "tap done")
        #expect(state.onlyOpen && state.text == "tap")
        state = FindScreen.setting(.filter("today"), on: true, filters: [], onlyOpen: false, text: "done")
        #expect(state.text == "done", "Another chip leaves the text alone")
        #expect(FindScreen.withoutDone("tap DONE ") == "tap " && FindScreen.withoutDone("doneness") == "doneness")
        // Pasted twice: the chip once, and no "done" left in the text.
        let pasted = try #require(FindScreen.absorbing("done done", language: language, tokens: [], filters: [],
                                                       onlyOpen: true))
        #expect(pasted.filters == ["done"] && !pasted.onlyOpen && pasted.text.isEmpty)
        let typed = try #require(FindScreen.absorbing("tap done ", language: language, tokens: [], filters: [],
                                                      onlyOpen: false))
        #expect(typed.filters == ["done"] && typed.text == "tap ", "The rest stays as typed")
        #expect(FindScreen.absorbing("tap don", language: language, tokens: [], filters: [], onlyOpen: false) == nil,
                "Nothing finished, nothing moves")
    }

    /// Open on its own with nothing open says so, not "No results for “”",
    /// with the done tasks it leaves out and the way to them.
    @Test func findsOpenWithNothingOpenSaysSo() throws {
        let phone = try TestPhone(seeded: true)
        let env = phone.env
        let calendar = env.settings.calendar
        let library = try library(phone)
        // Only what's done: nothing open to show.
        let pool = library.tasksInOutlineOrder(blocks: try blocks(phone)).filter(\.isCompleted)
        #expect(FindScreen.results(for: "", language: library.findQuery, pool: pool, now: env.now, calendar: calendar,
                                   onlyOpen: true).isEmpty)
        let done = FindScreen.doneLeftOut(by: "", language: library.findQuery, pool: pool, now: env.now, calendar: calendar)
        #expect(done == pool.filter(\.isCompleted).count && done > 0, "Every done task")
        let words = FindScreen.noResultsWords(query: "", done: done)
        #expect(words.title == "No open tasks" && words.message == "\(done) done tasks.")
        #expect(FindScreen.noResultsWords(query: "", done: 1).message == "1 done task.")
        #expect(FindScreen.noResultsWords(query: "", done: 0).message == "Nothing to do yet.")
        let searched = FindScreen.noResultsWords(query: "tap", done: 2)
        #expect(searched.title == "No results for “tap”" && searched.message == "2 done tasks match.")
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

    /// A repeat given to a done task without a date sets the rule alone;
    /// reopened on the phone, it repeats from today, its month's day
    /// anchored there, as one set on an open task does.
    @Test func aRepeatGivenWhileDoneStartsTodayOnceReopened() throws {
        let phone = try TestPhone(seeded: true)
        let store = phone.store
        let list = store.createList(title: "Chores")
        let task = store.appendBlock(kind: .task, text: "Sort the recycling", to: DocumentContext(listID: list.id))
        task.somedayChosen = true
        store.toggleCompletion(task)
        store.setRecurrence(.monthly, for: task)
        #expect(task.isCompleted && task.dueDate == nil && task.somedayChosen && task.recurrence?.frequency == .monthly,
                "Done, it takes the rule and no date")
        phone.env.actions.toggle(task)
        // The phone's clock, which reopening dates it by.
        let today = Calendar.current.startOfDay(for: phone.env.now)
        #expect(!task.isCompleted && task.dueDate == today && !task.somedayChosen)
        #expect(task.recurrence?.dayOfMonth == Calendar.current.component(.day, from: today), "Anchored to today")
    }

    /// Grouped by list, a repeat finished today sits under the list it was
    /// done in, after that list's rows; one done in a list the run doesn't
    /// show heads a group of its own, after the rest.
    @Test func theIPadsFinishedRepeatsGroupUnderTheirLists() throws {
        let phone = try TestPhone(seeded: true)
        let blocks = try blocks(phone)
        let library = try library(phone)
        let outline = library.taskRowsInOutlineOrder(blocks: blocks).filter { !$0.block.isCompleted }
        let rows = Array(outline.prefix(6))
        let lists = rows.map(\.block.listID).reduce(into: [UUID?]()) { if !$0.contains($1) { $0.append($1) } }
        let firstList = try #require(lists.first ?? nil)
        var inFirst = ActivityCompletion(taskID: UUID(), wasRecurring: true, date: phone.env.now, title: "Water the plants",
                                         listTitle: "Home")
        inFirst.listID = firstList
        var elsewhere = ActivityCompletion(taskID: UUID(), wasRecurring: true, date: phone.env.now, title: "Stretch",
                                           listTitle: "Gone")
        elsewhere.listID = UUID()
        let groups = TodayScreen.listGroups(rows, saved: [inFirst, elsewhere])
        #expect(groups.map(\.listID) == lists + [elsewhere.listID])
        let first = try #require(groups.first)
        let firstRows: [TodayPageRow.ID] = first.rows.map(\.id)
        let expected: [TodayPageRow.ID] = rows.filter { $0.block.listID == firstList }.map { TodayPageRow.ID.task($0.id) }
            + [TodayPageRow.ID.saved(inFirst.id)]
        #expect(firstRows == expected, "After its list's rows")
        let lastRows: [TodayPageRow.ID] = groups.last?.rows.map(\.id) ?? []
        #expect(lastRows == [TodayPageRow.ID.saved(elsewhere.id)])
        #expect(TodayScreen.listGroups([], saved: [inFirst]).map(\.listID) == [firstList], "With no run, under its list")
    }
}
