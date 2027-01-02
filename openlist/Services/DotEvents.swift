//
//  DotEvents.swift
//  openlist
//

import Foundation

/// Only an explicit send or retry can wake a dot. The private Site accepts
/// subscription renewals while the Mac is offline. No idle status probes.
@MainActor
final class DotEvents {
    private let connection: ChatGPTConnection
    private let post: DotSite.Post
    private var deliveries: [UUID: Task<Void, Never>] = [:]
    private var generation = UUID()
    private var inbox: DotInbox { DotInbox(connection: connection) }
    var delays: [Duration] = [.seconds(2), .seconds(8)]

    init(connection: ChatGPTConnection, post: @escaping DotSite.Post = DotSite.post) {
        self.connection = connection
        self.post = post
    }

    func check(_ site: DotSite) async throws -> Bool {
        let reply = try await post(site.request())
        guard reply.version == 1 else { throw DotSite.Failure.invalid }
        return reply.verified()
    }

    func stop() {
        generation = UUID()
        connection.dotSubscribed = false
        for item in deliveries.values { item.cancel() }
        deliveries.removeAll()
    }

    func dispatch() {
        guard connection.dotAvailable, connection.draftAccount?.dotToken != nil,
              let site = connection.draftAccount?.dotSite, site.ready else { stop(); return }
        connection.dotSubscribed = true
        let pending = connection.handoffs.values.filter { job in
            job.dot == .queued && job.pickupID == site.id && inbox.current(job)
        }
        let ids = Set(pending.map(\.id))
        for id in Array(deliveries.keys) where !ids.contains(id) {
            deliveries.removeValue(forKey: id)?.cancel()
        }
        for job in pending where deliveries[job.id] == nil {
            let current = generation
            deliveries[job.id] = Task { [weak self] in
                guard let self else { return }
                await deliver(job, site: site, current: current)
                if generation == current { deliveries[job.id] = nil }
            }
        }
    }

    private func deliver(_ job: ChatGPTConnection.Handoff, site: DotSite, current: UUID) async {
        let task = job.request.taskID
        func canSend() -> Bool {
            !Task.isCancelled && generation == current && connection.draftAccount?.dotSite == site &&
                connection.handoffs[task]?.dot == .queued && inbox.current(job)
        }
        for attempt in 0...delays.count {
            if attempt > 0 { try? await Task.sleep(for: delays[attempt - 1]) }
            guard canSend() else { return }
            do {
                let reply = try await post(site.request(job.id))
                guard canSend() else { return }
                guard reply.version == 1, reply.sent == true, reply.subscribed else { break }
                // Transport acceptance is distinct from a successful local claim.
                connection.handoffs[task]?.dot = .notified
                connection.checkpoint()
                return
            } catch DotSite.Failure.retry {
                continue
            } catch is URLError {
                continue
            } catch DotSite.Failure.denied, DotSite.Failure.unavailable {
                guard canSend() else { return }
                // An expired or revoked subscription needs a deliberate check.
                // Keep drafts and the local connection. Don't replay them later.
                for item in connection.handoffs.values where item.pickupID == site.id && item.dot == .queued {
                    connection.handoffs[item.request.taskID]?.dot = .retry
                }
                connection.updateWorkspaceAccount { $0.dotSite?.ready = false }
                stop()
                reportFailure(task)
                return
            } catch { break }
        }
        guard canSend() else { return }
        connection.handoffs[task]?.dot = .retry
        reportFailure(task)
    }

    // One update after the final attempt. A revoked connection can strand
    // several requests together, so signal only the one that discovered it.
    private func reportFailure(_ task: UUID) {
        connection.checkpoint()
        if let job = connection.handoffs[task] { connection.onAttention?(job) }
    }
}
