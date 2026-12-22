//
//  VoicePreview.swift
//  OpenlistiOS
//

import Foundation

/// What voice will make (`PhoneVoice`), as its page previews it, and what
/// Add saves: the same cards, so nothing shown is dropped and nothing
/// unshown is added. What's been taken out, the lists picked, and whether
/// Add has already gone, so it adds once.
struct VoicePreview {
    /// A task voice will make.
    struct Card: Identifiable {
        let id: String
        var title: String
        var listID: UUID?
        var steps: [String]
        var note: String?
        /// The heard task it is, once read.
        var task: SpokenTask?
        /// What changes its layout, for the preview's animation.
        var shape: String { "\(id)|\(steps.count)|\(note != nil)" }
    }

    /// The card said as a task with its steps or note, or the words so far
    /// as one task.
    static let outlineID = "outline"

    var removedSteps: Set<String> = []
    var removedNote = false
    var removedTasks: Set<UUID> = []
    /// Lists picked over the one said or the capture's, by card.
    var pickedLists: [String: UUID] = [:]
    /// Add was pressed while still listening or reading: add once read.
    var addsWhenRead = false
    /// Add has saved (or is saving): another press, or the reading
    /// finishing after it, adds nothing more.
    private(set) var hasAdded = false

    /// Listening again starts the preview over, keeping the lists picked.
    mutating func restart() {
        removedSteps = []
        removedNote = false
        removedTasks = []
        addsWhenRead = false
        hasAdded = false
    }

    /// Add's once-only gate: true the first time.
    mutating func beginAdding() -> Bool {
        guard !hasAdded else { return false }
        hasAdded = true
        return true
    }

    /// A save that failed can be tried again, without the tasks it `saved`
    /// before it failed.
    mutating func addingFailed(saved: [UUID]) {
        hasAdded = false
        removedTasks.formUnion(saved)
    }

    /// The preview: while listening, the outline read from the words so far
    /// (or the words as one task); once read, the outline as it was shown
    /// when the words make one, whatever the interpreter split them into,
    /// else each task heard.
    func cards(transcript: String, heard: [SpokenTask]?, lists: [(id: UUID, name: String)]) -> [Card] {
        let outline = SpokenOutline.read(transcript)
        if let heard {
            if let outline, let task = heard.first {
                guard !removedTasks.contains(task.id) else { return [] }
                return [outlineCard(outline, task: task, lists: lists)]
            }
            let kept = heard.filter { !removedTasks.contains($0.id) }
            return kept.map { task in
                let id = task.id.uuidString
                let picked = pickedLists[id] ?? (kept.count == 1 ? pickedLists[Self.outlineID] : nil)
                return Card(id: id, title: task.snapshot.title, listID: picked ?? task.listID, steps: [], task: task)
            }
        }
        if let outline { return [outlineCard(outline, task: nil, lists: lists)] }
        guard !transcript.isEmpty else { return [] }
        let parse = CaptureParse(transcript, lists: lists)
        return [Card(id: Self.outlineID, title: SpokenOutline.sentenceCase(parse.title),
                     listID: pickedLists[Self.outlineID] ?? parse.listID, steps: [])]
    }

    private func outlineCard(_ outline: SpokenOutline, task: SpokenTask?, lists: [(id: UUID, name: String)]) -> Card {
        let parse = CaptureParse(outline.title, lists: lists)
        let title = parse.title.isEmpty ? task?.snapshot.title ?? outline.title : parse.title
        return Card(id: Self.outlineID, title: title,
                    listID: pickedLists[Self.outlineID] ?? parse.listID ?? task?.listID,
                    steps: outline.steps.filter { !removedSteps.contains($0) },
                    note: removedNote ? nil : outline.note, task: task)
    }

    /// "Add task, 3 steps and note".
    static func addTitle(_ cards: [Card]) -> String {
        SpokenOutline.addTitle(tasks: cards.count, steps: cards.reduce(0) { $0 + $1.steps.count },
                               notes: cards.contains { $0.note != nil } ? 1 : 0)
    }

    /// What Add made.
    struct Saved {
        var tasks: [Block] = []
        /// The tasks and their steps, for the toast's Undo.
        var made: [Block] = []
        /// The heard tasks saved, for trying the rest again without them.
        var heardIDs: [UUID] = []
        var error: (any Error)?
        var unsavedTitle: String?
        /// The notes put on the tasks.
        var notes = 0
        var steps: Int { made.count - tasks.count }
    }

    /// Saves `cards` as they're shown: each heard task under its title and
    /// list, the outline's steps as its subtasks and its note on it.
    @MainActor
    static func save(_ cards: [Card], into store: Store, destinationID: UUID?, undatedDay: Date?, someday: Bool = false,
                     labels: [String] = [], calendar: Calendar = .current) -> Saved {
        let tasks = cards.compactMap { card -> SpokenTask? in
            guard var task = card.task else { return nil }
            task.listID = card.listID
            task.snapshot.title = card.title
            return task
        }
        let result = store.saveSpokenTasks(tasks, destinationID: destinationID, undatedDay: undatedDay,
                                           someday: someday, labels: labels, calendar: calendar)
        var saved = Saved(tasks: result.saved, made: result.saved,
                          heardIDs: tasks.prefix(result.saved.count).map(\.id), error: result.error,
                          unsavedTitle: result.unsaved.first?.snapshot.title)
        // Those saved before a failure too: they won't be offered again.
        for (card, task) in zip(cards.filter { $0.task != nil }, result.saved) {
            for step in card.steps {
                saved.made.append(store.insertChild(text: step, of: task, at: .last))
            }
            if let note = card.note {
                task.note = note
                task.touch()
                saved.notes += 1
            }
        }
        store.save()
        return saved
    }
}
