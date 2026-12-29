//
//  MCPTaskEvents.swift
//  openlist
//

#if canImport(OpenlistMCP)
import AppKit
import CryptoKit
import Foundation
import MCP
import OpenlistMCP
import SwiftData

/// The general library and the private Dots queue have separate catalogs,
/// credentials and subscriptions. Only the verified webhook transport is shared.
enum MCPTaskTopic: String, Codable, CaseIterable {
    case changed = "task.changed"
    case created = "task.created"
    case completed = "task.completed"
    case overdue = "task.overdue"

    private var summary: String {
        switch self {
        case .changed: "A task changed in this list, including additions, edits, moves, completion and removal. Recheck it by ID."
        case .created: "A task was created in Openlist."
        case .completed: "A task or one occurrence of a repeating task was completed."
        case .overdue: "An open task became overdue."
        }
    }

    var description: [String: Any] {
        let uuid = ["type": "string", "format": "uuid"]
        return [
            "name": rawValue, "description": summary, "delivery": ["push", "webhook"],
            "inputSchema": ["type": "object", "properties": ["list_id": uuid], "additionalProperties": false] as [String: Any],
            "payloadSchema": ["type": "object", "properties": ["task_id": uuid],
                              "required": ["task_id"], "additionalProperties": false] as [String: Any],
        ]
    }
}

struct MCPTaskFilter: Codable, Hashable {
    let topic: MCPTaskTopic
    let list: UUID?

    init(_ params: [String: Any]) throws {
        guard let name = params["name"] as? String, let topic = MCPTaskTopic(rawValue: name),
              let arguments = (params["arguments"] ?? [String: Any]()) as? [String: Any],
              Set(arguments.keys).isSubset(of: ["list_id"]) else { throw DotSubscription.Failure.invalid }
        self.topic = topic
        if let value = arguments["list_id"] {
            guard let text = value as? String, let id = UUID(uuidString: text) else { throw DotSubscription.Failure.invalid }
            list = id
        } else { list = nil }
    }

    var scope: String { list.map { #"{"list_id":"\#($0.uuidString)"}"# } ?? "{}" }
    func accepts(_ id: UUID, previous: UUID? = nil) -> Bool { list == nil || list == id || list == previous }
}

@MainActor
final class MCPTaskEvents {
    private typealias Failure = DotSubscription.Failure
    private struct Endpoint: Hashable {
        let filter: MCPTaskFilter
        let url: URL
    }
    private struct Receiver: Codable {
        let filter: MCPTaskFilter
        let webhook: DotSubscription
        let since: Date
    }
    private struct Listener {
        let filter: MCPTaskFilter
        let stream: MCPEventStream
        let since: Date
    }
    private struct Occurrence {
        let id: String
        let task: UUID
        let at: Date
    }

    private let store: Store
    private let defaults: UserDefaults
    private let post: DotSubscription.Transport
    private let now: () -> Date
    private var generation = UUID()
    private var key: SymmetricKey?
    private var owner: String?
    private var pending: [Endpoint: UUID] = [:]
    private var receivers: [String: Receiver] = [:]
    private var listeners: [UUID: Listener] = [:]
    private var queues: [String: [Occurrence]] = [:]
    private var sending: [String: Task<Void, Never>] = [:]
    private var expiry: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var rescan: Task<Void, Never>?
    private var checkedAt: Date?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    let preference: String
    private var savedKey: String { preference + ".receivers" }
    private static let maxSubscriptions = 16
    var delays: [Duration] = [.seconds(2), .seconds(8), .seconds(32)]
    var onCount: (Int) -> Void = { _ in }

    init(store: Store, defaults: UserDefaults, post: @escaping DotSubscription.Transport, now: @escaping () -> Date) {
        self.store = store
        self.defaults = defaults
        self.post = post
        self.now = now
        // A local restore is a separate library until the person returns to the original.
        let path = store.context.container.configurations.first?.url.standardizedFileURL.path ?? "memory"
        preference = "mcp.taskEvents." + SHA256.hash(data: Data(path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// Install once, after the existing capture and workspace observers.
    /// Never publish a tentative edit, a rollback, or a CloudKit import as a capture.
    func attach() {
        let activity = store.onCommittedTaskActivity
        store.onCommittedTaskActivity = { [weak self] events in
            activity?(events)
            self?.committed(events)
        }
        let saved = store.onDidSave
        store.onDidSave = { [weak self] in
            saved?()
            self?.libraryChanged()
        }
    }

    func resume(token: String) {
        stop()
        let secret = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(token.utf8)),
                                            info: Data(("Openlist library event subscriptions v1." + preference).utf8), outputByteCount: 32)
        key = secret
        owner = Data(HMAC<SHA256>.authenticationCode(for: Data("subscriber".utf8), using: secret)).base64EncodedString()
        if let bytes = defaults.data(forKey: savedKey) {
            do {
                let data = try AES.GCM.open(AES.GCM.SealedBox(combined: bytes), using: secret)
                let saved = try JSONDecoder().decode([Receiver].self, from: data)
                for item in saved where item.webhook.owner == owner && item.webhook.expires > now() { receivers[item.webhook.id] = item }
            } catch {
                // Keychain reset, or an unreadable record. Fail closed.
                defaults.removeObject(forKey: savedKey)
            }
        }
        for (center, name) in [(NotificationCenter.default, NSNotification.Name.NSSystemClockDidChange),
                               (.default, .NSSystemTimeZoneDidChange),
                               (.default, NSApplication.didBecomeActiveNotification),
                               (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification)] {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reschedule() }
            }
            observers.append((center, observer))
        }
        reschedule()
    }

    func stop(forget: Bool = false) {
        generation = UUID()
        for (center, observer) in observers { center.removeObserver(observer) }
        observers.removeAll()
        pending.removeAll()
        for worker in sending.values { worker.cancel() }
        sending.removeAll()
        queues.removeAll()
        receivers.removeAll()
        for listener in listeners.values { listener.stream.close() }
        listeners.removeAll()
        expiry?.cancel()
        deadline?.cancel()
        rescan?.cancel()
        rescan = nil
        checkedAt = nil
        key = nil
        owner = nil
        onCount(0)
        if forget { defaults.removeObject(forKey: savedKey) }
    }

    /// Keep the callback URL and signing material sealed with a key derived
    /// from the library's random, Keychain-backed token. Rotation revokes both.
    private func save(_ next: [String: Receiver]) throws {
        guard let key else { throw Failure.unavailable }
        if next.isEmpty {
            defaults.removeObject(forKey: savedKey)
        } else {
            let bytes = try JSONEncoder().encode(Array(next.values))
            guard let sealed = try AES.GCM.seal(bytes, using: key).combined else { throw Failure.unavailable }
            defaults.set(sealed, forKey: savedKey)
        }
        for id in receivers.keys where next[id] == nil {
            sending.removeValue(forKey: id)?.cancel()
            queues[id] = nil
        }
        receivers = next
    }

    /// A local client gets the same payload and filter without registering
    /// an external callback. Half the request slots remain available to tools.
    func listen(_ params: [String: Any]) throws -> MCPEventStream {
        guard key != nil, listeners.count < 8 else { throw Failure.unavailable }
        guard Set(params.keys).isSubset(of: ["name", "arguments", "_meta", "cursor", "heartbeatMs"]),
              params["cursor"] == nil || params["cursor"] is NSNull else { throw Failure.invalid }
        let filter = try MCPTaskFilter(params)
        let id = UUID()
        let stream = MCPEventStream { [weak self] in
            Task { @MainActor in
                guard let self, self.listeners.removeValue(forKey: id) != nil else { return }
                self.reschedule()
            }
        }
        listeners[id] = Listener(filter: filter, stream: stream, since: now())
        reschedule()
        return stream
    }

    func handle(_ method: String, parameters: [String: Any]) async throws -> [String: Any] {
        try Task.checkCancellation()
        guard let owner else { throw Failure.unavailable }
        if method == "events/list" {
            guard Set(parameters.keys).isSubset(of: ["_meta", "cursor"]),
                  parameters["cursor"] == nil || parameters["cursor"] is NSNull else { throw Failure.invalid }
            return ["events": MCPTaskTopic.allCases.map(\.description)]
        }
        let filter = try MCPTaskFilter(parameters)
        var params = parameters
        params["arguments"] = nil // Validated and normalized in the filter above.
        let url = try DotSubscription.callback(params, name: filter.topic.rawValue)
        let endpoint = Endpoint(filter: filter, url: url)
        let prior = receivers.values.first { $0.filter == filter && $0.webhook.url == url }
        switch method {
        case "events/subscribe":
            guard pending[endpoint] == nil, prior != nil || receivers.count + pending.count < Self.maxSubscriptions else {
                throw Failure.unavailable
            }
            let attempt = UUID(), current = generation
            pending[endpoint] = attempt
            defer { if pending[endpoint] == attempt { pending[endpoint] = nil } }
            let subscription = try await DotSubscription.prepare(params, owner: owner, saved: prior?.webhook, now: now(),
                                                                  post: post, name: filter.topic.rawValue, scope: filter.scope)
            try Task.checkCancellation()
            guard current == generation, pending[endpoint] == attempt, subscription.expires > now() else { throw Failure.unavailable }
            let since = prior.flatMap { $0.webhook.expires > now() ? $0.since : nil } ?? now()
            var next = receivers
            next[subscription.id] = Receiver(filter: filter, webhook: subscription, since: since)
            try save(next)
            reschedule()
            return subscription.acknowledgement
        case "events/unsubscribe":
            pending[endpoint] = nil
            if let prior { try remove(prior.webhook.id) }
            return [:]
        default: throw Failure.invalid
        }
    }

    private func remove(_ id: String) throws {
        var next = receivers
        next[id] = nil
        try save(next)
        reschedule()
    }

    private func reschedule() {
        expiry?.cancel()
        let stamp = now()
        let valid = receivers.filter { $0.value.webhook.expires > stamp }
        if valid.count != receivers.count {
            do { try save(valid) } catch { return stop(forget: true) }
        }
        onCount(valid.count + listeners.count)
        if let first = valid.values.map(\.webhook.expires).min() {
            expiry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, first.timeIntervalSince(stamp))))
                guard !Task.isCancelled else { return }
                self?.reschedule()
            }
        }
        checkDeadlines()
    }

    private func interested(in topic: MCPTaskTopic) -> Bool {
        receivers.values.contains { $0.filter.topic == topic } || listeners.values.contains { $0.filter.topic == topic }
    }

    private func committed(_ events: [ActivityEvent]) {
        let changes = interested(in: .changed)
        guard changes || interested(in: .created) || interested(in: .completed) else { return }
        let lists = Set(store.allLists().map(\.id))
        var sent = Set<UUID>()
        for event in events {
            guard let id = event.blockID else { continue }
            // One save can rename, move and schedule the same task. Send one
            // invalidation to each affected list and one to a library watcher.
            // Removing a task only needs its previously visible identity.
            if changes, !sent.contains(id) {
                let change = event.change
                let before = change?.before?.listID.flatMap { lists.contains($0) ? $0 : nil }
                let after = event.listID.flatMap { lists.contains($0) ? $0 : nil }
                let wasVisible = before != nil && change?.before?.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                let isVisible = after != nil && (change?.after?.title ?? event.title).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                if let list = after ?? before, wasVisible || isVisible,
                   change?.before != nil || change?.after != nil || store.block(id: id)?.isTask == true {
                    sent.insert(id)
                    publish(.changed, list: list, previous: before,
                            event: Occurrence(id: "evt_change_" + event.id.uuidString, task: id, at: event.timestamp))
                }
            }
            let topic: MCPTaskTopic
            switch event.kind {
            case .created: topic = .created
            case .completed: topic = .completed
            default: continue
            }
            guard let list = event.listID, lists.contains(list),
                  let block = store.block(id: id), block.isTask, !block.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            publish(topic, list: list, event: Occurrence(id: "evt_" + event.id.uuidString, task: id, at: event.timestamp))
        }
    }

    func libraryChanged() {
        guard interested(in: .overdue), rescan == nil else { return }
        rescan = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let self else { return }
            rescan = nil
            checkDeadlines()
        }
    }

    /// Only a subscriber for overdue tasks needs a timer. Inspect committed
    /// state again at the next boundary, since tasks can move or be completed.
    func checkDeadlines() {
        deadline?.cancel()
        guard interested(in: .overdue) else { checkedAt = nil; return }
        let stamp = now(), after = checkedAt ?? stamp, calendar = Calendar.current
        let context = ModelContext(store.context.container)
        let query = FetchDescriptor<Block>(predicate: #Predicate { $0.dueDate != nil && !$0.isCompleted && $0.trashID == nil })
        guard let tasks = try? context.fetch(query), let lists = try? context.fetch(FetchDescriptor<TaskList>()) else { return }
        let active = ListHierarchy(lists).activeIDs.subtracting(lists.filter(\.waitsInInbox).map(\.id))
        let watchers = (receivers.values.map(\.filter) + listeners.values.map(\.filter)).filter { $0.topic == .overdue }
        var next: Date?
        for task in tasks where task.isTask {
            guard let list = task.listID, active.contains(list), let due = task.dueDate,
                  watchers.contains(where: { $0.accepts(list) }),
                  !task.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let at = task.includesTime ? due : calendar.dateInterval(of: .day, for: due)?.end ?? due
            if at > stamp {
                next = min(next ?? at, at)
            } else if at > after {
                let identity = "\(task.id):\(task.occurrenceID):\(at.timeIntervalSince1970)"
                let hash = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
                publish(.overdue, list: list, event: Occurrence(id: "evt_" + hash, task: task.id, at: at))
            }
        }
        checkedAt = max(after, stamp)
        if let next {
            deadline = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, next.timeIntervalSince(stamp))))
                guard !Task.isCancelled else { return }
                self?.checkDeadlines()
            }
        }
    }

    private func publish(_ topic: MCPTaskTopic, list: UUID, previous: UUID? = nil, event: Occurrence) {
        for item in listeners.values where item.filter.topic == topic && item.filter.accepts(list, previous: previous) {
            guard topic != .overdue || event.at > item.since else { continue }
            item.stream.send(id: event.id, name: topic.rawValue, timestamp: event.at, data: ["task_id": .string(event.task.uuidString)])
        }
        for (id, item) in receivers where item.filter.topic == topic && item.filter.accepts(list, previous: previous) && item.webhook.expires > now() {
            guard topic != .overdue || event.at > item.since else { continue }
            // At most one in-flight POST per receiver, with a bounded backlog.
            if (queues[id]?.count ?? 0) >= 512 { queues[id]?.removeFirst() }
            queues[id, default: []].append(event)
            guard sending[id] == nil else { continue }
            sending[id] = Task { [weak self] in
                while !Task.isCancelled, let self, let event = queues[id]?.first {
                    queues[id]?.removeFirst()
                    await deliver(event, to: id)
                }
                if !Task.isCancelled { self?.sending[id] = nil }
            }
        }
    }

    private func deliver(_ event: Occurrence, to id: String) async {
        for attempt in 0...delays.count {
            if attempt > 0 { try? await Task.sleep(for: delays[attempt - 1]) }
            guard !Task.isCancelled, let receiver = receivers[id], receiver.webhook.expires > now() else { return }
            do {
                let request = try receiver.webhook.delivery(eventID: event.id, name: receiver.filter.topic.rawValue,
                                                            payload: ["task_id": event.task.uuidString], started: event.at, now: now())
                let reply = try await post(request)
                guard !Task.isCancelled else { return }
                if reply.status == 410, receivers[id]?.webhook == receiver.webhook {
                    try remove(id)
                    return
                }
                if !reply.transient { return }
            } catch { if Task.isCancelled { return } }
        }
    }
}
#endif
