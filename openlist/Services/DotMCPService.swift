//
//  DotMCPService.swift
//  openlist
//

#if canImport(OpenlistMCP)
import Foundation
import Observation
import OpenlistMCP
import MCP

/// A separate port, bearer and tool catalog from the general Openlist MCP
/// server. The library adapter is intentionally not reachable from here.
@Observable @MainActor
final class DotMCPService {
    enum Status: Equatable { case off, starting, running, unavailable }
    #if OPENLIST_DEV
    static let defaultPort: UInt16 = 45876
    #else
    static let defaultPort: UInt16 = 45875
    #endif

    private let connection: ChatGPTConnection
    private let port: UInt16
    private let inbox: DotInbox
    private let events: DotEvents
    let pickup = DotPickupTunnel()
    private(set) var status = Status.off
    private(set) var endpoint: String?
    /// A successful client handshake in this session, never a dot subscription.
    private(set) var lastCatalogRead: Date?
    @ObservationIgnored private var server: LocalMCPServer?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var lifecycle: Task<Void, Never>?
    @ObservationIgnored private var listeners: [UUID: MCPEventStream] = [:]
    @ObservationIgnored private var lastActivity: Activity?
    @ObservationIgnored private var awaitingPickup: Set<UUID> = []
    @ObservationIgnored private var pickupWindow: Task<Void, Never>?
    @ObservationIgnored var pickupDuration: Duration = .seconds(300)
    private struct Activity: Equatable {
        let running: Bool
        let subscribed: Bool
    }

    init(connection: ChatGPTConnection, port: UInt16 = DotMCPService.defaultPort,
         post: @escaping DotSubscription.Transport = DotHTTPS.send) {
        self.connection = connection
        self.port = port
        inbox = DotInbox(connection: connection)
        events = DotEvents(connection: connection, post: post)
    }

    var enabled: Bool { connection.connected && connection.active?.dotToken != nil }
    var openRequestCount: Int { connection.handoffs.values.filter { inbox.current($0) }.count }
    var subscriptionEnd: Date? {
        guard let record = connection.active?.dotSubscription else { return nil }
        return (try? JSONDecoder().decode(DotSubscription.self, from: record))?.expires
    }
    var hasAssignments: Bool {
        connection.handoffs.values.contains { job in
            guard job.dot != nil else { return false }
            switch job.state {
            case .running, .questions: return true
            default: return false
            }
        }
    }

    func attach() {
        connection.onDotChange = { [weak self] in self?.refresh() }
        events.onActivityChange = { [weak self] in self?.publishActivity() }
        events.readyForDelivery = { [weak self] in
            guard let self else { return false }
            guard connection.active?.dotPickup != nil else { return true }
            return await pickup.readyForDelivery()
        }
        refresh()
    }

    func setEnabled(_ value: Bool) {
        guard value != enabled, connection.connected, ReviewSession.identifier == nil else { return }
        let next = value ? HandoffJournal.makeKey().base64EncodedString() : nil
        guard connection.updateWorkspaceAccount({ account in
            account.dotToken = next
            account.dotSubscription = nil
        }) else { return }
        refresh()
        if !value {
            for job in Array(connection.handoffs.values) where job.dot != nil {
                if case .running = job.state, !inbox.restorePrevious(job) {
                    connection.receive(job, state: .failed(.interrupted))
                }
            }
        }
    }

    /// A change to the catalog needs review before any new or saved tunnel can use it.
    private var privateCatalog: Bool {
        Set(DotInbox.Tool.allCases.map(\.rawValue)) == ["list_handoffs", "claim_handoff", "ask_handoff", "return_handoff"]
    }

    /// No clipboard, shell, URL supplied by the user or general library token.
    func connectPickup(id: String, key: String) {
        let current = generation
        guard authorized(current), status == .running, let token, let endpoint,
              !connection.dotSubscribed, !pickup.configured, privateCatalog
        else { return }
        pickup.configure(id: id, key: key, token: token, endpoint: endpoint) { [weak self] in
            guard let self, authorized(current) else { return false }
            return connection.updateWorkspaceAccount { $0.dotPickup = .init(tunnelID: id, runtimeKey: key) }
        }
        publishActivity()
    }

    @discardableResult
    func forgetSubscription() -> Bool {
        pickup.close()
        events.stop()
        if listeners.isEmpty { resetActivity() }
        guard connection.updateWorkspaceAccount({ account in
            account.dotSubscription = nil
            account.dotPickup = nil
        }) else {
            connection.notice = "Pickup stopped. Unlock Keychain to remove the saved connection."
            return false
        }
        return true
    }

    func retry() { refresh(restart: true) }

    func waitForTransition() async { await lifecycle?.value }

    enum Configuration { case json, codex, name, command, urlKey, url, tokenKey, token }

    func configuration(bundle: URL = Bundle.main.bundleURL, format: Configuration = .json) throws -> String {
        guard status == .running, let endpoint, let token, authorized(generation) else { throw ChatGPTError.unavailable }
        let command = bundle.appendingPathComponent("Contents/MacOS/openlist-mcp").path
        switch format {
        case .name: return "openlist-handoffs"
        case .command: return command
        case .urlKey: return "OPENLIST_MCP_URL"
        case .url: return endpoint
        case .tokenKey: return "OPENLIST_MCP_TOKEN"
        case .token: return token
        case .json: break
        case .codex:
            // Quote paths as basic TOML strings, including quotes and backslashes.
            func quote(_ value: String) throws -> String {
                let encoder = JSONEncoder()
                encoder.outputFormatting = .withoutEscapingSlashes
                return String(decoding: try encoder.encode(value), as: UTF8.self)
                    .replacingOccurrences(of: "\u{7f}", with: "\\u007f")
            }
            return """
            [mcp_servers.openlist-handoffs]
            command = \(try quote(command))

            [mcp_servers.openlist-handoffs.env]
            OPENLIST_MCP_URL = \(try quote(endpoint))
            OPENLIST_MCP_TOKEN = \(try quote(token))
            """
        }
        let settings = [
            "command": command,
            "env": ["OPENLIST_MCP_URL": endpoint, "OPENLIST_MCP_TOKEN": token],
        ] as [String: Any]
        let bytes = try JSONSerialization.data(withJSONObject: ["mcpServers": ["openlist-handoffs": settings]],
                                               options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: bytes, as: UTF8.self)
    }

    private func authorized(_ expected: UUID) -> Bool {
        expected == generation && enabled && token == connection.active?.dotToken && connection.dotAvailable
    }

    private func catalogRead(_ current: UUID) {
        guard authorized(current) else { return }
        lastCatalogRead = .now
    }

    private func refresh(restart: Bool = false) {
        let next = enabled && ReviewSession.identifier == nil ? connection.active?.dotToken : nil
        if next == token && !restart {
            if status == .running {
                publishActivity()
                events.dispatch()
            }
            return
        }
        let old = server, prior = lifecycle
        pickup.close()
        for listener in listeners.values { listener.close() }
        listeners.removeAll()
        resetActivity()
        connection.dotAvailable = false
        events.stop()
        generation = UUID()
        let current = generation
        token = next
        server = nil
        endpoint = nil
        lastCatalogRead = nil
        status = next == nil ? .off : .starting
        lifecycle = Task { [weak self] in
            await prior?.value
            await old?.stop()
            guard let self, generation == current, let next else { return }
            do {
                let tools = try DotInbox.Tool.allCases.map { tool in
                    MCPTool(name: tool.rawValue, description: tool.summary, inputSchema: try Self.value(tool.schema),
                            annotations: .init(readOnlyHint: tool == .list, destructiveHint: false,
                                               idempotentHint: true, openWorldHint: false))
                }
                let candidate = LocalMCPServer(port: port, token: next, tools: tools, version: "1.0", onCatalogRead: { [weak self] in
                    await self?.catalogRead(current)
                }, events: { [weak self] method, fields in
                    guard let self else { return .unavailable }
                    return await self.event(method, fields, current)
                }) { [weak self] name, fields in
                    guard let self else { throw CancellationError() }
                    return try await self.tool(name, fields, current)
                }
                server = candidate
                let actual = try await candidate.start()
                guard generation == current, connection.connected, next == connection.active?.dotToken else {
                    await candidate.stop()
                    return
                }
                endpoint = "http://127.0.0.1:\(actual)/mcp"
                status = .running
                connection.dotAvailable = true
                if let saved = connection.active?.dotPickup, let endpoint, privateCatalog {
                    pickup.configure(id: saved.tunnelID, key: saved.runtimeKey, token: next, endpoint: endpoint)
                }
                events.resume()
                publishActivity()
            } catch {
                if generation == current { server = nil; status = .unavailable }
            }
        }
    }

    private static func value(_ fields: [String: Any]) throws -> MCPValue {
        try JSONDecoder().decode(MCPValue.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    private static func object(_ fields: [String: MCPValue]) throws -> [String: Any] {
        let data = try JSONEncoder().encode(fields)
        guard let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw DotInbox.Failure.invalid }
        return value
    }

    private func tool(_ name: String, _ fields: [String: MCPValue], _ current: UUID) throws -> MCPToolResult {
        try Task.checkCancellation()
        guard authorized(current), let tool = DotInbox.Tool(rawValue: name) else { throw CancellationError() }
        defer { publishActivity() }
        do {
            let value = try Self.value(inbox.call(tool, arguments: Self.object(fields)))
            let text = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
            return .init(content: [.text(text)], structuredContent: Optional.some(value), isError: false)
        } catch let reason as DotInbox.Failure {
            return .init(content: [.text(reason.rawValue)], isError: true)
        }
    }

    private func event(_ method: String, _ fields: [String: MCPValue], _ current: UUID) async -> MCPEventReply {
        guard authorized(current), !Task.isCancelled else { return .unavailable }
        do {
            if method == "events/stream" {
                guard fields["name"] == "handoff.activity", Set(fields.keys).isSubset(of: ["name", "arguments", "_meta", "cursor", "heartbeatMs"]),
                      fields["arguments"] == nil || fields["arguments"] == .object([:]),
                      fields["cursor"] == nil || fields["cursor"] == .null else { return .invalidParams }
                guard listeners.count < 4 else { return .unavailable }
                let id = UUID()
                let stream = MCPEventStream { [weak self] in
                    Task { @MainActor in
                        guard let self else { return }
                        self.listeners[id] = nil
                        if self.listeners.isEmpty && !self.pickup.configured { self.resetActivity() }
                    }
                }
                listeners[id] = stream
                publishActivity(adding: id)
                return .stream(stream)
            }
            var response = try await events.handle(method, parameters: Self.object(fields))
            guard authorized(current) else { return .unavailable }
            if method == "events/list", var catalog = response["events"] as? [[String: Any]] {
                catalog.append([
                    "name": "handoff.activity", "description": "Whether the private queue needs the tunnel. No assignment details.",
                    "delivery": ["push"],
                    "inputSchema": ["type": "object", "properties": [String: String](), "additionalProperties": false] as [String: Any],
                    "payloadSchema": [
                        "type": "object", "properties": ["running": ["type": "boolean"], "subscribed": ["type": "boolean"]],
                        "required": ["running", "subscribed"], "additionalProperties": false,
                    ] as [String: Any],
                ])
                response["events"] = catalog
            }
            return .success(try Self.value(response))
        } catch DotSubscription.Failure.invalid { return .invalidParams }
        catch DotSubscription.Failure.callback(let reason) { return .callbackFailed(reason: reason) }
        catch { return .unavailable }
    }

    private func resetActivity() {
        pickupWindow?.cancel()
        pickupWindow = nil
        awaitingPickup.removeAll()
        lastActivity = nil
    }

    /// Give a new request time to be picked up. An unanswered request must
    /// not keep the tunnel open indefinitely. A claim keeps it open until
    /// the dot replies, asks a question, or the person takes the task back.
    private func publishActivity(adding id: UUID? = nil) {
        guard !listeners.isEmpty || pickup.configured else { return }
        let jobs = connection.handoffs.values.filter { inbox.current($0) }
        let queued = Set(jobs.filter { $0.dot == .queued || $0.dot == .notified }.map(\.id))
        if queued.isEmpty {
            pickupWindow?.cancel()
            pickupWindow = nil
        } else if !queued.isSubset(of: awaitingPickup) || connection.dotSubscribed && lastActivity?.subscribed != true {
            pickupWindow?.cancel()
            pickupWindow = Task { [weak self, pickupDuration] in
                try? await Task.sleep(for: pickupDuration)
                guard !Task.isCancelled, let self else { return }
                pickupWindow = nil
                publishActivity()
            }
        }
        awaitingPickup = queued
        let activity = Activity(running: pickupWindow != nil || jobs.contains { $0.dot == .claimed }, subscribed: connection.dotSubscribed)
        let changed = lastActivity != activity
        lastActivity = activity
        pickup.update(running: activity.running, subscribed: activity.subscribed)
        guard !listeners.isEmpty else { return }
        let event = "evt_" + UUID().uuidString
        for (key, listener) in listeners where changed || key == id {
            listener.send(id: event, name: "handoff.activity", timestamp: .now,
                          data: ["running": .bool(activity.running), "subscribed": .bool(activity.subscribed)])
        }
    }
}
#endif
