//
//  T3Events.swift
//  openlist
//

import Foundation

/// Only milestones that can change whose turn it is. Activity and results are
/// always read through T3's authenticated tools, never inferred from event text.
nonisolated enum T3Event: String, CaseIterable {
    case settled = "thread.run_settled"
    case question = "thread.needs_input"
    case answered = "thread.input_resolved"

    struct Unavailable: Error {}
    enum Signal: Equatable {
        case active
        case resync
        case changed(String)
    }

    func subscribe(_ request: inout URLRequest, id: Int, threads: Set<String>) throws {
        let version = "2026-07-28"
        let meta: [String: Any] = [
            "io.modelcontextprotocol/protocolVersion": version,
            "io.modelcontextprotocol/clientCapabilities": ["extensions": ["io.modelcontextprotocol/events": [String: Any]()]],
            "io.modelcontextprotocol/clientInfo": ["name": "openlist", "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"],
        ]
        let params: [String: Any] = ["name": rawValue, "arguments": ["threadIds": threads.sorted()],
                                     "cursor": NSNull(), "heartbeatMs": 30_000, "_meta": meta]
        request.setValue(version, forHTTPHeaderField: "MCP-Protocol-Version")
        request.setValue("events/stream", forHTTPHeaderField: "Mcp-Method")
        request.setValue(rawValue, forHTTPHeaderField: "Mcp-Name")
        request.timeoutInterval = 75
        request.httpBody = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "method": "events/stream", "params": params])
    }

    struct Parser {
        let name: T3Event
        let id: Int
        let threads: Set<String>
        private var line = Data()
        private var afterCR = false
        private var data = Data()
        private var recent: [String] = []
        private var active = false

        init(name: T3Event, id: Int, threads: Set<String>) {
            self.name = name
            self.id = id
            self.threads = threads
        }

        // SSE uses empty lines to dispatch and permits LF, CR or CRLF. Limit
        // the frame as it arrives, even if the peer never finishes a line.
        mutating func read(_ byte: UInt8) throws -> Signal? {
            let skip = afterCR && byte == 10
            afterCR = byte == 13
            if skip { return nil }
            guard line.count + data.count < 512 * 1024 else { throw Unavailable() }
            guard byte == 10 || byte == 13 else { line.append(byte); return nil }
            defer { line.removeAll(keepingCapacity: true) }
            if line.starts(with: "data:".utf8) {
                data.append(line.dropFirst(5))
                data.append(10)
            }
            guard line.isEmpty, !data.isEmpty else { return nil }
            defer { data.removeAll(keepingCapacity: true) }
            guard let message = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  message["jsonrpc"] as? String == "2.0" else { throw Unavailable() }
            if message["id"] as? Int == id {
                if active { throw T3Failure.closed }
                throw Unavailable()
            }
            guard let params = message["params"] as? [String: Any],
                  let meta = params["_meta"] as? [String: Any],
                  meta["io.modelcontextprotocol/subscriptionId"] as? Int == id else { return nil }
            switch message["method"] as? String {
            case "notifications/events/active":
                if active { return params["truncated"] as? Bool == true ? .resync : nil }
                active = true
                return .active
            case "notifications/events/event":
                guard active, params["name"] as? String == name.rawValue, let payload = params["data"] as? [String: Any],
                      let thread = payload["threadId"] as? String, threads.contains(thread),
                      let event = params["eventId"] as? String, !event.isEmpty, !recent.contains(event) else { return nil }
                recent.append(event)
                if recent.count > 64 { recent.removeFirst() }
                return .changed(thread)
            case "notifications/events/terminated": throw T3Failure.closed
            default: return nil // Heartbeats and SSE comments never cause a request.
            }
        }
    }
}

/// One filtered subscription per milestone, shared by all unfinished chats.
/// The first doubles as the compatibility check for older copies of T3.
@MainActor
final class T3Events {
    private(set) var threads: [UUID: String] = [:]
    private(set) var legacy = false
    private(set) var suspended = false
    private var streams: [T3Event: Task<Void, Never>] = [:]
    private var active: Set<T3Event> = []
    private var opening: Task<Void, Never>?
    var ready: Bool { legacy || active.count == T3Event.allCases.count }

    enum Update {
        case read(UUID)
        case disconnected
        case signedOut
    }

    func stop() {
        close()
        threads.removeAll()
        legacy = false
        suspended = false
    }

    private func close() {
        opening?.cancel()
        opening = nil
        for stream in streams.values { stream.cancel() }
        streams.removeAll()
        active.removeAll()
    }

    func watch(_ next: [UUID: String], client: T3Client, resume: Bool = false, update: @escaping @MainActor (Update) -> Void) {
        guard next != threads || resume && suspended else { return }
        let previous = threads
        close()
        threads = next
        suspended = false
        guard !threads.isEmpty else { return }
        if legacy {
            for (id, thread) in threads where previous[id] != thread { update(.read(id)) }
        } else {
            // A server that accepts HTTP but never confirms all subscriptions
            // must not leave an assignment stuck. Bound only the handshake.
            opening = Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, let self, !ready else { return }
                useLegacy(update)
            }
            start(.settled, client: client, update: update)
        }
    }

    private func useLegacy(_ update: @MainActor (Update) -> Void) {
        close()
        legacy = true
        for id in threads.keys { update(.read(id)) }
    }

    private func start(_ name: T3Event, client: T3Client, update: @escaping @MainActor (Update) -> Void) {
        let filter = Set(threads.values)
        streams[name] = Task { [weak self] in
            do {
                try await client.stream(name, threads: filter) { [weak self] signal in
                    guard !Task.isCancelled, let self else { return }
                    switch signal {
                    case .active:
                        guard active.insert(name).inserted else { return }
                        if name == .settled {
                            start(.question, client: client, update: update)
                            start(.answered, client: client, update: update)
                        }
                        // Reading once *after* subscribing covers setup, resubscription
                        // and missed events while asleep, even if T3 lost its cursor.
                        if active.count == T3Event.allCases.count {
                            opening?.cancel()
                            opening = nil
                            for id in threads.keys { update(.read(id)) }
                        }
                    case .resync:
                        if ready { for id in threads.keys { update(.read(id)) } }
                    case .changed(let thread):
                        if active.count == T3Event.allCases.count, let id = threads.first(where: { $0.value == thread })?.key {
                            update(.read(id))
                        }
                    }
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                if error as? T3Failure == .signedOut {
                    close()
                    update(.signedOut)
                } else if error is T3Event.Unavailable {
                    useLegacy(update)
                } else {
                    close()
                    suspended = true
                    update(.disconnected)
                }
            }
        }
    }
}
