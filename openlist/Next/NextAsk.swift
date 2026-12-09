//
//  NextAsk.swift
//  openlist
//
//  "New task, or ask Openlist…": when what's typed into a composer is a
//  question (`AskOpenlist.isQuestion`) and Apple Intelligence is here,
//  Return asks instead of adding. The answer, from the on-device model
//  reading a copy of the library, shows in a quiet card above the
//  composer with "Add as task instead"; esc dismisses it. Nothing leaves
//  the device and nothing is changed.
//

import SwiftUI

/// One question and its answer, as a list's composer asks it, in Today's
/// answer card (`NXAsked`, `NXAnswerCard`).
@Observable @MainActor
final class NXAsker {
    private(set) var asked: NXAsked?
    /// Where the question was asked, so only that composer shows the card.
    private(set) var place: String?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let model = AskOpenlist()

    var isShowing: Bool { asked != nil }

    /// Whether Return on `text` asks rather than adds.
    static func asks(_ text: String) -> Bool {
        AskOpenlist.isQuestion(text) && AskOpenlist.isAvailable()
    }

    /// Asks `question` about the library's open tasks and the last four
    /// weeks' done ones, from the composer at `place`.
    func ask(_ question: String, library: NextLibrary, place: String, now: Date = .now) {
        work?.cancel()
        asked = NXAsked(question: question)
        self.place = place
        let tasks = Self.askable(library, now: now)
        work = Task { [weak self] in
            guard let self else { return }
            let answer = await self.model.answer(question, tasks: tasks, now: now)
            guard !Task.isCancelled, self.asked?.question == question else { return }
            self.asked?.answer = answer ?? "Openlist couldn’t answer that just now. Try asking another way."
            self.asked?.failed = answer == nil
        }
    }

    func dismiss() {
        work?.cancel()
        work = nil
        asked = nil
        place = nil
    }

    /// The tasks the model may read: every open one, and those done in the
    /// last four weeks, as Today's composer gives it.
    static func askable(_ library: NextLibrary, now: Date) -> [AskableTask] {
        let cutoff = now.addingTimeInterval(-28 * 86_400)
        return library.tasks.filter { !$0.isCompleted || ($0.completedAt ?? .distantPast) > cutoff }.map { task in
            AskableTask(title: task.displayTitle, list: library.list(task.listID)?.displayTitle ?? "Inbox",
                        when: task.dueDate, includesTime: task.includesTime, deadline: task.deadline,
                        isEvening: task.isEvening, isSomeday: task.isSomeday, isFlagged: task.isFlagged,
                        completedAt: task.isCompleted ? task.completedAt : nil, note: task.note)
        }
    }
}
