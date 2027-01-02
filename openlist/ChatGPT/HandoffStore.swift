//
//  HandoffStore.swift
//  openlist
//

import Foundation
import SwiftData

extension Store {
    func candidate(for task: Block) -> HandoffCandidate? {
        guard let listID = task.listID, canHandOff(task) else { return nil }
        return HandoffCandidate(taskID: task.id, listID: listID, title: task.text)
    }

    /// Use the same activity facts as Changes. A paste can produce several,
    /// but a restore, sync import, failed save or edit isn't a fresh capture.
    func connectHandoffs(_ connection: ChatGPTConnection,
                         permits: @escaping (Block) -> Bool = { _ in true },
                         automatic: @escaping (Block) -> Bool = { _ in true }) {
        connection.currentTask = { [weak self] request in
            guard let self, let task = block(id: request.taskID), task.text == request.title,
                  task.listID == request.listID, canHandOff(task), permits(task) else { return false }
            return request.note == nil || task.note == request.note
        }
        connection.planner.eligible = { [weak self] item in
            guard let self, let task = block(id: item.taskID) else { return false }
            return permits(task) && candidate(for: task) == item
        }
        onCommittedTaskActivity = { [weak self, weak connection] events in
            guard let self, let connection, connection.draftAccount != nil,
                  connection.planner.automatic || connection.hasWork else { return }
            var seen = Set<UUID>()
            for event in events {
                guard let id = event.blockID, seen.insert(id).inserted else { continue }
                if let entry = connection.planner.entries[id], !connection.planner.eligible(entry.candidate) {
                    connection.planner.dismiss(id)
                }
                if let job = connection.handoffs[id], job.request.agent == .dot,
                   case .running = job.state, connection.currentTask?(job.request) != true {
                    connection.discard(job)
                }
                guard connection.connected, connection.planner.automatic, event.kind == .created,
                      let task = block(id: id), automatic(task), let candidate = candidate(for: task) else { continue }
                // Only titles the user captured here. Accepting a checklist or
                // receiving tasks from an agent must never feed a request loop.
                if let source = task.source {
                    guard let kind = source.kind, [.voice, .quickCapture].contains(kind) else { continue }
                }
                connection.planner.suggest(candidate, automatic: true)
            }
        }
        connection.reconcileWorkspace = { [weak connection] in
            guard let connection else { return }
            for item in Array(connection.planner.entries.values) where !connection.planner.eligible(item.candidate) {
                connection.planner.dismiss(item.candidate.taskID)
            }
            for job in Array(connection.handoffs.values) where job.request.agent == .dot {
                if case .running = job.state, connection.currentTask?(job.request) != true {
                    connection.discard(job)
                }
            }
        }
        connection.reconcileWorkspace?()
    }
}
