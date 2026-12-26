//
//  NextVoiceDraft.swift
//  openlist
//

import AppKit
import Foundation
import Observation

/// Voice capture on the Mac (MacVoice): what the "Heard so far" card and
/// the listening pill show, and what they do. Every Mac voice route starts
/// it (`VoicePanel`): hold fn, the voice shortcut, ⌥⌘R, Quick capture's
/// mic, the Say Tasks control, Siri and the menu bar.
///
/// While listening, each finished sentence is read into a row as it's said
/// (`SpokenReading`), corrections and all; the sentence still being said
/// waits under them. Once listening stops, Apple Intelligence reads it all
/// where it can, splitting what the rules can't, and the rows wait for ↵,
/// or are saved at once with "Save spoken tasks without review".
@Observable @MainActor
final class NXVoiceDraft {
    /// How listening started, which is how it stops.
    enum Trigger: Equatable {
        /// fn held down: letting go stops.
        case fn
        /// The global voice shortcut, or ⌥⌘R in Openlist: pressing it again stops.
        case key(String)
        /// A button, the Say Tasks control, Siri or the menu bar: a pause stops.
        case click

        /// The pill's words for stopping: the words before the key, the key, and after.
        var stopHint: (lead: String?, key: String?, trail: String) {
            switch self {
            case .fn: ("release", "fn", "to stop")
            case let .key(key): (nil, key, "to stop")
            case .click: (nil, nil, "pause to stop")
            }
        }
    }

    /// Where the tasks go: the list the window shows, or Inbox from another
    /// app; due today when they come from Today; with a label screen's label.
    struct Destination: Equatable {
        var listID: UUID?
        var forToday = false
        var labelID: UUID?
        /// The day a task said with none is planned for, over `forToday`'s
        /// today, and whether it's that day's evening: the new-task row's.
        var day: Date?
        var isEvening = false
        var someday = false

        /// The day a task said with none gets, if any.
        func undatedDay(now: Date = .now) -> Date? {
            day ?? (forToday ? NXFormat.day(offset: 0, now: now) : nil)
        }
    }

    /// Where Type instead goes when the microphone is off: the typed field
    /// of where voice was started.
    enum Typing: Equatable {
        /// Quick capture, over any app: the global shortcut, fn, Siri, the
        /// Say Tasks control, the menu bar and Quick capture's own mic.
        case quickCapture
        /// The window's new-task row where you are: ⌥⌘R, a mic in the window
        /// and the row's Say it instead.
        case window
    }

    /// A task heard, as a row of the card.
    struct Row: Identifiable {
        let id: Int
        var task: SpokenTask
    }

    /// What ↵ added, as the toast says it.
    struct Added: Equatable {
        var count: Int
        var undone = false

        var text: String {
            undone ? "Undid \(count == 1 ? "1 task" : "\(count) tasks")" : "Added \(count == 1 ? "1 task" : "\(count) tasks")"
        }
    }

    @ObservationIgnored let store: Store
    @ObservationIgnored let settings: AppSettings
    /// The window's workbench, which takes what's added in as its own
    /// captures: Undo, Changes, fresh rows and reminders.
    @ObservationIgnored weak var workbench: Workbench?
    let voice = VoiceCapture()

    private(set) var rows: [Row] = []
    /// The words still being said: not a task yet.
    private(set) var pending = ""
    private(set) var trigger = Trigger.click
    private(set) var destination = Destination()

    var suggestedLabel: TaskLabel? { destination.labelID.flatMap { store.label(id: $0) } }

    func removeSuggestedLabel() { destination.labelID = nil }
    private(set) var typing = Typing.quickCapture
    /// The card and pill are up.
    private(set) var isOpen = false
    /// What ↵ just added, which the toast shows with Undo.
    private(set) var added: Added?
    /// The rows ↵ added, which the card collapses with into the toast.
    private(set) var sent: [Row] = []
    /// Why the tasks weren't all added; they stay for another try.
    private(set) var saveFailure: String?
    #if DEBUG
    /// A review session's pointer over a row, which shows its ×.
    var reviewHoverRow: Int?
    #endif

    /// Rows kept from before this run of listening (saying more), which
    /// the new words don't read again.
    @ObservationIgnored private var kept: [Row] = []
    @ObservationIgnored private var nextKey = 0
    /// Where this run's keys start.
    @ObservationIgnored private var runBase = 0
    /// Rows × took out while listening, by key.
    @ObservationIgnored private var droppedKeys: Set<Int> = []
    /// Every title heard while listening, by key, × or not.
    @ObservationIgnored private var heardTitles: [Int: String] = [:]
    /// ↵ while listening: add everything once it's read.
    @ObservationIgnored private var addsWhenRead = false
    @ObservationIgnored private var vocabulary = SpokenCapture.Vocabulary()
    @ObservationIgnored private var dismissal: Task<Void, Never>?
    @ObservationIgnored private var observing = false
    @ObservationIgnored private let fallbackUndoManager = UndoManager()
    @ObservationIgnored private var undoManager: UndoManager?
    @ObservationIgnored private weak var undoWorkbench: Workbench?
    @ObservationIgnored private var undoBatch: Int?
    @ObservationIgnored private var undoLabel: String?
    /// Told when listening ends, however it ends, so a held fn lets go.
    @ObservationIgnored var onListeningEnded: (() -> Void)?
    /// Type instead: the card has gone; the voice panel opens the typed
    /// field `typing` names, aimed where the voice would have filed.
    @ObservationIgnored var onTypeInstead: ((Typing, Destination) -> Void)?

    init(store: Store, settings: AppSettings) {
        self.store = store
        self.settings = settings
        fallbackUndoManager.groupsByEvent = false
    }

    // MARK: State

    /// Listening, or getting ready to.
    var isListening: Bool {
        switch voice.phase {
        case .preparing, .listening: true
        default: false
        }
    }

    /// Apple Intelligence reading what was said.
    var isReading: Bool { voice.phase == .understanding }

    /// Why it couldn't listen, or heard nothing.
    var failure: VoiceCaptureFailure? {
        if case let .failed(failure) = voice.phase { failure } else { nil }
    }

    /// The speech model's download, when it has a progress.
    var downloadProgress: Double? {
        if case let .preparing(progress) = voice.phase { progress } else { nil }
    }

    var startedAt: Date? { voice.listener.listeningSince }

    /// Where a row goes: the list it named, else the draft's, else Inbox.
    func list(for row: Row) -> TaskList? {
        store.list(id: row.task.listID).flatMap { $0.isEffectivelyArchived ? nil : $0 }
            ?? store.list(id: destination.listID) ?? store.inboxList()
    }

    // MARK: Listening

    /// Starts listening for `trigger`, or answers it while listening: the
    /// key that started it stops it; a hold of fn or a click while
    /// listening changes nothing. Over rows waiting for ↵, it listens for
    /// more, keeping them and where they go. Returns whether it started.
    @discardableResult
    func start(_ trigger: Trigger, destination: Destination, typing: Typing = .quickCapture,
               source: VoiceListener.Source = .capture) -> Bool {
        if isListening || isReading {
            if isListening, case .key = trigger, trigger == self.trigger { stop() }
            return false
        }
        dismissal?.cancel()
        dismissal = nil
        let resumes = isOpen && added == nil && !rows.isEmpty
        if !resumes {
            rows = []
            kept = []
            self.destination = destination
            self.typing = typing
            added = nil
            sent = []
        }
        kept = rows
        runBase = nextKey
        droppedKeys = []
        heardTitles = [:]
        pending = ""
        saveFailure = nil
        addsWhenRead = false
        self.trigger = trigger
        isOpen = true
        vocabulary = SpokenCapture.Vocabulary(lists: store.allLists().filter { !$0.waitsInInbox }, labels: store.allLabels())
        voice.onHeard = { [weak self] tasks in self?.heard(tasks) }
        voice.start(source, vocabulary: vocabulary, afterCapture: settings.afterVoiceCapture, hasDraft: resumes,
                    length: trigger == .fn ? .held : .capture, splitsSentences: true)
        if !observing { observe() }
        return true
    }

    /// Stop, fn let go, or the key again: stops listening, and the rows wait
    /// for ↵, or are saved without review when Settings says so.
    func stop() {
        guard isListening else { return }
        voice.stop()
    }

    /// fn let go: stops what holding it started.
    func releaseFn() {
        if trigger == .fn { stop() }
    }

    /// ↵: adds every row and everything still being heard. While
    /// listening, once what was said is read; while Apple Intelligence reads
    /// it, at once, read a sentence a task without it.
    func addAll() {
        if isListening {
            addsWhenRead = true
            voice.stop()
            return
        }
        if isReading {
            addsWhenRead = true
            // `heard` saves what this reads; a reading not under way yet
            // saves once it's done.
            voice.skipReading()
            return
        }
        save()
    }

    /// Escape: stops listening and forgets what was heard; over the toast,
    /// puts it away.
    func discard() {
        let wasListening = isListening
        voice.cancel()
        rows = []
        kept = []
        pending = ""
        saveFailure = nil
        close()
        if wasListening { listeningEnded() }
    }

    /// The microphone is off for Openlist ("Openlist can't hear you"):
    /// voice can't listen until Settings allows it.
    var isMicrophoneOff: Bool { failure == .microphoneDenied && rows.isEmpty }

    /// Type instead: the card goes, and the typed field of where voice was
    /// started opens in its place, aimed at the same list and day.
    func typeInstead() {
        let typing = typing, destination = destination
        discard()
        onTypeInstead?(typing, destination)
    }

    /// Open Settings: Privacy & Security › Microphone, and the card goes.
    func openMicrophoneSettings() {
        if let url = NXMicOffCard.settingsURL { NSWorkspace.shared.open(url) }
        discard()
    }

    /// The × on a row: leaves it out.
    func drop(_ id: Int) {
        guard rows.contains(where: { $0.id == id }) else { return }
        rows.removeAll { $0.id == id }
        kept.removeAll { $0.id == id }
        droppedKeys.insert(id)
        if rows.isEmpty, !isListening, !isReading { close() }
    }

    /// The words heard so far, read again as they change.
    private func observe() {
        observing = isOpen
        guard isOpen else { return }
        let words = withObservationTracking {
            (voice.listener.confirmed, voice.listener.tentative, voice.phase)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        switch words.2 {
        case .preparing, .listening:
            read(confirmed: words.0, tentative: words.1)
        case let .failed(failure):
            listeningEnded()
            pending = ""
            // Nothing more heard over rows already waiting: they wait on,
            // or are added when ↵ asked for them.
            if failure == .nothingHeard, !rows.isEmpty {
                voice.dismissFailure()
                if addsWhenRead { save() }
            } else if failure == .nothingHeard {
                addsWhenRead = false
                dismiss(after: 2.5)
            }
        case .idle:
            break
        case .understanding:
            listeningEnded()
        }
    }

    private func read(confirmed: String, tentative: String) {
        let reading = SpokenReading.read(confirmed, final: false, vocabulary: vocabulary, reference: .now)
        pending = [reading.pending, tentative.trimmingCharacters(in: .whitespacesAndNewlines)]
            .filter { !$0.isEmpty }.joined(separator: " ")
        let heard = reading.tasks.map { Row(id: runBase + $0.key, task: $0.task) }
        heardTitles = Dictionary(heard.map { ($0.id, $0.task.snapshot.title.lowercased()) }, uniquingKeysWith: { first, _ in first })
        let live = heard.filter { !droppedKeys.contains($0.id) }
        nextKey = max(nextKey, (live.map(\.id).max() ?? runBase - 1) + 1)
        rows = kept + live
    }

    /// What was said, read once listening stopped: the rows as they'll be
    /// added. A row read the same keeps its place on the card.
    private func heard(_ tasks: [SpokenTask]) {
        var live = rows.filter { row in !kept.contains { $0.id == row.id } }
        var result: [Row] = []
        for task in withoutDropped(tasks) {
            if let index = live.firstIndex(where: { $0.task.snapshot.title.caseInsensitiveCompare(task.snapshot.title) == .orderedSame }) {
                result.append(Row(id: live[index].id, task: task))
                live.remove(at: index)
            } else {
                result.append(Row(id: nextKey, task: task))
                nextKey += 1
            }
        }
        pending = ""
        rows = kept + result
        listeningEnded()
        if addsWhenRead || voice.completionMode == .saveAutomatically { save() }
    }

    /// `tasks` without those × took out. Read again they have no keys, so
    /// each is told by which of the tasks with its title it was: one said
    /// again after × stays.
    private func withoutDropped(_ tasks: [SpokenTask]) -> [SpokenTask] {
        guard !droppedKeys.isEmpty else { return tasks }
        var dropped: [String: [Bool]] = [:]
        for (key, title) in heardTitles.sorted(by: { $0.key < $1.key }) { dropped[title, default: []].append(droppedKeys.contains(key)) }
        let read = Dictionary(grouping: tasks) { $0.snapshot.title.lowercased() }
        var seen: [String: Int] = [:]
        return tasks.filter { task in
            let title = task.snapshot.title.lowercased()
            let index = seen[title, default: 0]
            seen[title] = index + 1
            guard let marks = dropped[title] else { return true }
            // Said more often than it was read: it goes only if × took each.
            if (read[title]?.count ?? 0) < marks.count { return marks.contains(false) }
            return index >= marks.count || !marks[index]
        }
    }

    private func listeningEnded() {
        onListeningEnded?()
    }

    // MARK: Saving

    /// Adds the rows, each to the list it named or the draft's, as one
    /// Undo; the card goes, and the toast says what was added. Rows that
    /// couldn't be added stay, with why.
    private func save() {
        addsWhenRead = false
        let tasks = rows.map(\.task)
        guard !tasks.isEmpty else {
            close()
            return
        }
        let label = suggestedLabel.map { [$0.name.lowercased()] } ?? []
        let result = store.saveSpokenTasks(tasks, destinationID: destination.listID ?? store.inboxList()?.id,
                                           undatedDay: destination.undatedDay(), undatedEvening: destination.isEvening,
                                           someday: destination.someday, labels: label, calendar: settings.calendar)
        let unsaved = Set(result.unsaved.map(\.id))
        sent = rows.filter { !unsaved.contains($0.task.id) }
        rows = rows.filter { unsaved.contains($0.task.id) }
        kept = []
        if !result.saved.isEmpty { registerUndo(result.saved, opened: result.opened) }
        if let error = result.error, let first = result.unsaved.first {
            saveFailure = "“\(first.snapshot.title)” wasn’t added. \(error.localizedDescription) Try again."
            return
        }
        saveFailure = nil
        added = Added(count: result.saved.count)
        dismiss(after: NXMotion.toastDwell)
    }

    private func registerUndo(_ blocks: [Block], opened: [UUID]) {
        guard let workbench else { return }
        let manager = workbench.undoManager ?? fallbackUndoManager
        workbench.separateUndoStep(using: manager)
        manager.beginUndoGrouping()
        workbench.didAddSpoken(blocks, opened: opened, showsTray: false, using: manager)
        workbench.onScheduleReminders?(blocks.map(\.id))
        manager.endUndoGrouping()
        undoManager = manager
        undoWorkbench = workbench
        undoBatch = workbench.log.first?.batch
        undoLabel = manager.undoActionName
    }

    /// The toast's Undo, and ⌘Z over it: takes back what ↵ added, while
    /// nothing has been done since.
    var canUndo: Bool {
        guard let added, !added.undone, let undoBatch, let undoWorkbench, undoWorkbench.log.first?.batch == undoBatch,
              let undoManager else { return false }
        _ = undoWorkbench.canUndo
        return undoManager.canUndo && undoManager.undoActionName == undoLabel
    }

    func undo() {
        guard canUndo, let undoManager, var added else { return }
        undoManager.undo()
        undoBatch = nil
        added.undone = true
        self.added = added
        dismiss(after: 2)
    }

    // MARK: Closing

    private func dismiss(after seconds: Double) {
        dismissal?.cancel()
        dismissal = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, !self.isListening, !self.isReading else { return }
            if self.failure != nil || self.added != nil || self.rows.isEmpty { self.close() }
        }
    }

    private func close() {
        dismissal?.cancel()
        dismissal = nil
        if failure != nil { voice.dismissFailure() }
        isOpen = false
        added = nil
        sent = []
        rows = []
        kept = []
        pending = ""
    }
}

extension Workbench {
    /// Where tasks said in the window go: the list on show while it takes
    /// tasks, else Inbox; due today from Today, or while new tasks go to
    /// Today; with a label screen's label, as the window's capture files.
    func voiceDestination() -> NXVoiceDraft.Destination {
        if navigator.route.planningPeriod != nil, let place = newTaskPlace(calendar: settings.calendar) {
            return Self.voiceDestination(for: place, inbox: store.inboxList()?.id)
        }
        let routeListID: UUID? = if case let .list(id) = navigator.route { id } else { nil }
        let chosen = store.list(id: routeListID).flatMap { $0.isEffectivelyArchived ? nil : $0 }
        let labelID: UUID? = if case let .label(id) = navigator.route { id } else { nil }
        return NXVoiceDraft.Destination(listID: chosen?.id ?? store.inboxList()?.id,
                                        forToday: navigator.route == .today,
                                        labelID: labelID)
    }
}
