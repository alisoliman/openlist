//
//  DotEvents.swift
//  openlist
//

import Foundation

/// A queue remains usable from local MCP even without a subscription. Delivery
/// starts only for explicitly assigned work, after the receiver proves ownership.
@MainActor
final class DotEvents {
    private let connection: ChatGPTConnection
    private let post: DotSubscription.Transport
    private var inbox: DotInbox { DotInbox(connection: connection) }
    private var active: DotSubscription?
    private var deliveries: [UUID: Task<Void, Never>] = [:]
    private var expiry: Task<Void, Never>?
    private var generation = UUID()
    private var preparing: UUID?
    private var pendingURL: URL?
    var onActivityChange: () -> Void = {}
    var readyForDelivery: () async -> Bool = { true }
    var delays: [Duration] = [.seconds(2), .seconds(8), .seconds(32)]

    init(connection: ChatGPTConnection, post: @escaping DotSubscription.Transport = DotHTTPS.send) {
        self.connection = connection
        self.post = post
    }

    private var owner: String? {
        guard connection.connected, connection.dotAvailable,
              let account = connection.active, account.dotToken != nil else { return nil }
        return account.id
    }

    func handle(_ method: String, parameters: [String: Any]) async throws -> [String: Any] {
        typealias Failure = DotSubscription.Failure
        try Task.checkCancellation()
        guard let id = owner else { throw Failure.unavailable }
        switch method {
        case "events/list":
            guard Set(parameters.keys).isSubset(of: ["_meta", "cursor"]),
                  parameters["cursor"] == nil || parameters["cursor"] is NSNull else { throw Failure.invalid }
            return DotSubscription.catalog
        case "events/subscribe":
            let url = try DotSubscription.callback(parameters)
            guard preparing == nil else { throw Failure.unavailable }
            let attempt = UUID(), current = generation
            preparing = attempt
            pendingURL = url
            defer { if preparing == attempt { preparing = nil; pendingURL = nil } }
            let result = try await DotSubscription.prepare(parameters, owner: id, saved: active, now: .now, post: post)
            try Task.checkCancellation()
            guard current == generation, preparing == attempt, owner == id, result.expires > .now else { throw Failure.unavailable }
            let encoded = try JSONEncoder().encode(result)
            guard connection.updateWorkspaceAccount({ $0.dotSubscription = encoded }) else { throw Failure.unavailable }
            install(result)
            return result.acknowledgement
        case "events/unsubscribe":
            let url = try DotSubscription.callback(parameters)
            if pendingURL == url { preparing = nil; pendingURL = nil }
            if active?.url == url, active?.owner == id { try forget() }
            return [:]
        default: throw Failure.invalid
        }
    }

    func forget() throws {
        if !connection.updateWorkspaceAccount({ $0.dotSubscription = nil }) { throw DotSubscription.Failure.unavailable }
        stop()
    }

    func resume() {
        guard let id = owner, let bytes = connection.active?.dotSubscription,
              let saved = try? JSONDecoder().decode(DotSubscription.self, from: bytes),
              saved.owner == id, saved.expires > .now else { stop(); return }
        install(saved)
    }

    private func install(_ subscription: DotSubscription) {
        stop()
        active = subscription
        connection.dotSubscribed = true
        onActivityChange()
        let current = generation
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, subscription.expires.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self, generation == current else { return }
            stop()
        }
        // An event interrupted by a refresh retains its original occurrence ID.
        dispatch(retrying: true)
    }

    func stop() {
        generation = UUID()
        preparing = nil
        pendingURL = nil
        connection.dotSubscribed = false
        active = nil
        onActivityChange()
        expiry?.cancel()
        expiry = nil
        for item in deliveries.values { item.cancel() }
        deliveries.removeAll()
    }

    func dispatch(retrying: Bool = false) {
        guard let active, owner == active.owner, active.expires > .now else {
            if active != nil { stop() }
            return
        }
        let pending = connection.handoffs.values.filter { job in
            (job.dot == .queued || job.dot == .retry) && inbox.current(job)
        }
        let ids = Set(pending.map(\.id))
        for id in Array(deliveries.keys) where !ids.contains(id) {
            deliveries.removeValue(forKey: id)?.cancel()
        }
        for job in pending where deliveries[job.id] == nil && (job.dot == .queued || retrying) {
            let current = generation
            deliveries[job.id] = Task { [weak self] in
                guard let self else { return }
                await deliver(job, subscription: active, current: current)
                if generation == current { deliveries[job.id] = nil }
            }
        }
    }

    private func canDeliver(_ job: ChatGPTConnection.Handoff, _ subscription: DotSubscription, _ current: UUID) -> Bool {
        guard !Task.isCancelled, generation == current, owner == subscription.owner, subscription.expires > .now,
              let latest = connection.handoffs[job.request.taskID], latest.id == job.id,
              [.queued, .retry].contains(latest.dot), inbox.current(latest) else { return false }
        return true
    }

    private func deliver(_ job: ChatGPTConnection.Handoff, subscription: DotSubscription, current: UUID) async {
        for attempt in 0...delays.count {
            if attempt > 0 { try? await Task.sleep(for: delays[attempt - 1]) }
            guard canDeliver(job, subscription, current), await readyForDelivery() else { break }
            guard canDeliver(job, subscription, current) else { return }
            do {
                let request = try subscription.delivery(id: job.id, started: job.started, now: .now)
                let reply = try await post(request)
                guard canDeliver(job, subscription, current) else { return }
                if reply.accepted {
                    connection.handoffs[job.request.taskID]?.dot = .notified
                    connection.checkpoint()
                    onActivityChange()
                    return
                }
                if reply.status == 410 {
                    connection.handoffs[job.request.taskID]?.dot = .queued
                    connection.checkpoint()
                    do { try forget() } catch { stop() }
                    return
                }
                if !reply.transient { break }
            } catch {
                guard canDeliver(job, subscription, current) else { return }
            }
        }
        if canDeliver(job, subscription, current) {
            // Only offer manual retry after the automatic attempts have
            // finished. A retry reuses this occurrence and reopens pickup.
            connection.handoffs[job.request.taskID]?.dot = .retry
            connection.checkpoint()
            onActivityChange()
        }
    }
}
