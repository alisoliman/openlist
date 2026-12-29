//
//  VoicePreview.swift
//  OpenlistiOS
//

import Foundation

/// What voice will make (`PhoneVoice`), as its page previews it, and what
/// Add saves. What's been taken out, the lists picked, and whether
/// Add has already gone, so it adds once.
struct VoicePreview {
    /// Equal words at two positions are still separate steps.
    struct Step: Hashable {
        let position: Int
        let title: String
    }

    /// A task voice will make.
    struct Card: Identifiable {
        let id: String
        var title: String
        var listID: UUID?
        var steps: [Step]
        var note: String?
        /// The heard task it is, once read.
        var task: SpokenTask?
        /// What changes its layout, for the preview's animation.
        var shape: String { "\(id)|\(steps.count)|\(note != nil)" }
    }

    /// The card said as a task with its steps or note, or the words so far
    /// as one task.
    static let outlineID = "outline"

    var removedSteps: Set<Step> = []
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

    func cards(transcript: String, heard: [SpokenTask]?, lists: [(id: UUID, name: String)]) -> [Card] {
        let outline = SpokenOutline.read(transcript)
        if let heard {
            let group = outline == nil ? nil : Self.outlineGroup(
                SpokenCorrection.parts(of: transcript, vocabulary: .init(lists: lists), reference: .now), heard: heard)
            let kept = heard.indices.filter { !removedTasks.contains(heard[$0].id) }
            return kept.compactMap { index in
                let task = heard[index]
                if let group, group.range.contains(index) {
                    guard group.range.lowerBound == index else { return nil }
                    return outlineCard(group.outline, task: task, lists: lists)
                }
                let id = task.id.uuidString
                let picked = pickedLists[id] ?? (group == nil && kept.count == 1 ? pickedLists[Self.outlineID] : nil)
                return Card(id: id, title: task.snapshot.title, listID: picked ?? task.listID, steps: [], task: task)
            }
        }
        if let outline { return [outlineCard(outline, task: nil, lists: lists)] }
        guard !transcript.isEmpty else { return [] }
        let parse = CaptureParse(transcript, lists: lists)
        return [Card(id: Self.outlineID, title: SpokenOutline.sentenceCase(parse.title),
                     listID: pickedLists[Self.outlineID] ?? parse.listID, steps: [])]
    }

    /// Correct the task the preview shows, even if the interpreter
    /// returned its steps as separate tasks. Keep any later tasks.
    static func groupSteps(_ words: String, _ heard: [SpokenTask]) -> [SpokenTask] {
        guard heard.count > 1, let group = outlineGroup([.said(words)], heard: heard) else { return heard }
        var tasks = heard
        tasks.removeSubrange((group.range.lowerBound + 1)..<group.range.upperBound)
        return tasks
    }

    private static func outlineGroup(_ parts: [SpokenCorrection.Part], heard: [SpokenTask])
        -> (outline: SpokenOutline, range: Range<Int>)? {
        var sentences: [String] = []
        for part in parts {
            switch part {
            case .correction(.drop): _ = sentences.popLast()
            case .correction(.amend): break
            case .said(let words):
                for sentence in words.components(separatedBy: "\n") {
                    if !sentences.isEmpty, sentence.range(of: SpokenOutline.noteCue, options: [.anchored, .regularExpression, .caseInsensitive]) != nil {
                        sentences[sentences.count - 1] += " " + sentence
                    } else {
                        sentences.append(sentence)
                    }
                }
            }
        }
        guard heard.count > 1, sentences.count > 1 else {
            return SpokenOutline.read(sentences.joined(separator: " ")).map { ($0, heard.indices) }
        }
        for (index, sentence) in sentences.enumerated() {
            guard let outline = SpokenOutline.read(sentence) else { continue }
            let before = sentences.prefix(index).joined(separator: " ")
            let start = heard.prefix { SpokenCapture.isGrounded($0.snapshot.title, in: before) }.count
            guard start < heard.count, SpokenCapture.isGrounded(heard[start].snapshot.title, in: sentence) else { continue }
            let details = (outline.steps + [outline.note ?? ""]).joined(separator: " ")
            let after = sentences.dropFirst(index + 1).joined(separator: " ")
            let end = heard[(start + 1)...].firstIndex {
                !SpokenCapture.isGrounded($0.snapshot.title, in: details) || SpokenCapture.isGrounded($0.snapshot.title, in: after)
            }
            return (outline, start..<(end ?? heard.count))
        }
        return nil
    }

    private func outlineCard(_ outline: SpokenOutline, task: SpokenTask?, lists: [(id: UUID, name: String)]) -> Card {
        let heading = SpokenCapture.task(from: outline.title, vocabulary: .init(lists: lists), reference: .now)
        let title = heading?.snapshot.title ?? task?.snapshot.title ?? outline.title
        let steps = outline.steps.enumerated().map { Step(position: $0.offset, title: $0.element) }
        return Card(id: Self.outlineID, title: title,
                    listID: pickedLists[Self.outlineID] ?? task?.listID ?? heading?.listID,
                    steps: steps.filter { !removedSteps.contains($0) },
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
                saved.made.append(store.insertChild(text: step.title, of: task, at: .last))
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
