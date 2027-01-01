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
    /// A successful client handshake in this session, never a dot subscription.
    private(set) var lastCatalogRead: Date?
    @ObservationIgnored private var server: LocalMCPServer?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var lifecycle: Task<Void, Never>?

    init(connection: ChatGPTConnection, port: UInt16 = DotMCPService.defaultPort,
         post: @escaping DotSite.Post = DotSite.post) {
        self.connection = connection
        self.port = port
        inbox = DotInbox(connection: connection)
        events = DotEvents(connection: connection, post: post)
    }

    var enabled: Bool { connection.draftAccount?.dotToken != nil }
    var site: DotSite? { connection.draftAccount?.dotSite }

    func attach() {
        connection.onDotChange = { [weak self] in self?.refresh() }
        refresh()
    }

    func stopDelivery() { events.stop() }

    func enableManualPickup() async {
        do {
            try await connection.prepareDotWorkspace()
            try Task.checkCancellation()
            setEnabled(true)
        } catch is CancellationError {
        } catch { connection.notice = ChatGPTError.keychain.errorDescription }
    }

    func setEnabled(_ value: Bool) {
        guard value != enabled, connection.draftAccount != nil, ReviewSession.identifier == nil else { return }
        let next = value ? HandoffJournal.makeKey().base64EncodedString() : nil
        guard connection.updateWorkspaceAccount({ account in
            account.dotToken = next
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

    enum PairError: Error { case changed, pending, keychain }

    /// Called from a user action. The CLI cannot enable pickup or overwrite
    /// an existing local credential. Check again after the network suspension.
    func pair(_ invitation: DotInvitation?) async throws -> Bool {
        guard ReviewSession.identifier == nil, var candidate = invitation?.site ?? site else { throw PairError.changed }
        guard invitation?.valid != false, invitation == nil || site == nil else { throw PairError.changed }
        let current = generation, existing = site
        do { try await connection.prepareDotWorkspace() }
        catch { throw PairError.keychain }
        guard generation == current, let account = connection.draftAccount else { throw PairError.changed }
        if let invitation {
            guard account.dotToken == invitation.queueToken ||
                    (!invitation.existingEntry && account.dotToken == nil) else { throw PairError.pending }
        }
        candidate.ready = try await events.check(candidate)
        try Task.checkCancellation()
        guard generation == current, invitation?.valid != false,
              connection.draftAccount?.id == account.id, site == existing,
              connection.draftAccount?.dotToken == account.dotToken, !connection.busy else { throw PairError.changed }
        guard connection.updateWorkspaceAccount({ saved in
            if let invitation { saved.dotToken = invitation.queueToken }
            saved.dotSite = candidate
        }) else { throw PairError.keychain }
        refresh()
        await waitForTransition()
        guard status == .running, site == candidate else { throw PairError.changed }
        return candidate.ready
    }

    @discardableResult
    func useLocalOnly() -> Bool {
        guard connection.updateWorkspaceAccount({ $0.dotSite = nil }) else { return false }
        events.stop()
        return true
    }

    func retry() { refresh(restart: true) }

    func waitForTransition() async { await lifecycle?.value }

    enum Configuration { case json, codex, name, command, urlKey, url, tokenKey, token }

    func configuration(bundle: URL = Bundle.main.bundleURL, format: Configuration = .json) throws -> String {
        guard status == .running, let endpoint, let token, authorized(generation) else { throw ChatGPTError.unavailable }
        let command = bundle.appendingPathComponent("Contents/MacOS/openlist-mcp").path
        switch format {
        case .name: return DotInbox.serverName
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
            [mcp_servers.\(DotInbox.serverName)]
            command = \(try quote(command))

            [mcp_servers.\(DotInbox.serverName).env]
            OPENLIST_MCP_URL = \(try quote(endpoint))
            OPENLIST_MCP_TOKEN = \(try quote(token))
            """
        }
        let settings = [
            "command": command,
            "env": ["OPENLIST_MCP_URL": endpoint, "OPENLIST_MCP_TOKEN": token],
        ] as [String: Any]
        let bytes = try JSONSerialization.data(withJSONObject: ["mcpServers": [DotInbox.serverName: settings]],
                                               options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: bytes, as: UTF8.self)
    }

    private func authorized(_ expected: UUID) -> Bool {
        expected == generation && enabled && token == connection.draftAccount?.dotToken && connection.dotAvailable
    }

    private func catalogRead(_ current: UUID) {
        guard authorized(current) else { return }
        lastCatalogRead = .now
    }

    private func refresh(restart: Bool = false) {
        let next = enabled && ReviewSession.identifier == nil ? connection.draftAccount?.dotToken : nil
        if next == token && !restart {
            if status == .running {
                events.dispatch()
            }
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
                }) { [weak self] name, fields in
                    guard let self else { throw CancellationError() }
                    return try await self.tool(name, fields, current)
                }
                server = candidate
                let actual = try await candidate.start()
                guard generation == current, next == connection.draftAccount?.dotToken else {
                    await candidate.stop()
                    return
                }
                endpoint = "http://127.0.0.1:\(actual)/mcp"
                status = .running
                connection.dotAvailable = true
                events.dispatch()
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
            return .init(content: [.text(text)], structuredContent: Optional.some(value), isError: false)
        } catch let reason as DotInbox.Failure {
            return .init(content: [.text(reason.rawValue)], isError: true)
        }
    }
}
#endif
