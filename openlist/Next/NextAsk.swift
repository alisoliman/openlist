//
//  NextAsk.swift
//  openlist
//
//  A list's composer asks Openlist as Today's does (`NXComposerAsk`): when
//  what's typed is a question and Apple Intelligence is here, Return asks
//  instead of adding, and the answer shows in Today's answer card above the
//  composer. Nothing leaves the device and nothing is changed.
//

import Foundation

extension NXComposerAsk {
    /// The tasks the model may read: every open one, and those done in the
    /// last four weeks, as Today's composer gives it.
    @MainActor
    static func askable(_ library: NextLibrary, now: Date = .now) -> [AskableTask] {
        let cutoff = now.addingTimeInterval(-28 * 86_400)
        return library.tasks.filter { !$0.isCompleted || ($0.completedAt ?? .distantPast) > cutoff }.map { task in
            AskableTask(title: task.displayTitle, list: library.list(task.listID)?.displayTitle ?? "Inbox",
                        when: task.dueDate, includesTime: task.includesTime, deadline: task.deadline,
                        isEvening: task.isEvening, isSomeday: task.isSomeday, isFlagged: task.isFlagged,
                        completedAt: task.isCompleted ? task.completedAt : nil, note: task.note)
        }
    }
}
