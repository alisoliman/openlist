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
    private(set) var status = Status.off
    private(set) var endpoint: String?
    @ObservationIgnored private var server: LocalMCPServer?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var lifecycle: Task<Void, Never>?

    init(connection: ChatGPTConnection, port: UInt16 = DotMCPService.defaultPort,
         post: @escaping DotSubscription.Transport = DotHTTPS.send) {
        self.connection = connection
        self.port = port
        inbox = DotInbox(connection: connection)
        events = DotEvents(connection: connection, post: post)
    }

    var enabled: Bool { connection.connected && connection.active?.dotToken != nil }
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

    func forgetSubscription() {
        do { try events.forget() }
        catch { connection.notice = "Couldn’t remove the subscription. Unlock this Mac and try again." }
    }

    func retry() { refresh(restart: true) }

    func waitForTransition() async { await lifecycle?.value }

    enum Configuration { case json, codex }

    func configuration(bundle: URL = Bundle.main.bundleURL, format: Configuration = .json) throws -> String {
        guard status == .running, let endpoint, let token, authorized(generation) else { throw ChatGPTError.unavailable }
        let command = bundle.appendingPathComponent("Contents/MacOS/openlist-mcp").path
        if format == .codex {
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

    private func refresh(restart: Bool = false) {
        let next = enabled && ReviewSession.identifier == nil ? connection.active?.dotToken : nil
        if next == token && !restart {
            if status == .running { events.dispatch() }
            return
        }
        let old = server, prior = lifecycle
        connection.dotAvailable = false
        events.stop()
        generation = UUID()
        let current = generation
        token = next
        server = nil
        endpoint = nil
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
                let candidate = LocalMCPServer(port: port, token: next, tools: tools, version: "1.0", events: { [weak self] method, fields in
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
                events.resume()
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
        do {
            let value = try Self.value(inbox.call(tool, arguments: Self.object(fields)))
            let text = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
            return .init(content: [.text(text: text, annotations: nil, _meta: nil)], structuredContent: Optional.some(value), isError: false)
        } catch let reason as DotInbox.Failure {
            return .init(content: [.text(text: reason.rawValue, annotations: nil, _meta: nil)], isError: true)
        }
    }

    private func event(_ method: String, _ fields: [String: MCPValue], _ current: UUID) async -> MCPEventReply {
        guard authorized(current) else { return .unavailable }
        do {
            let response = try await events.handle(method, parameters: Self.object(fields))
            guard authorized(current) else { return .unavailable }
            return .success(try Self.value(response))
        } catch DotSubscription.Failure.invalid { return .invalidParams }
        catch DotSubscription.Failure.callback(let reason) { return .callbackFailed(reason: reason) }
        catch { return .unavailable }
    }
}
#endif
