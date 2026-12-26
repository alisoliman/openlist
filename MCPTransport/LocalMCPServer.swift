import Foundation

/// An authenticated, IPv4-loopback-only, stateless MCP endpoint at `/mcp`.
///
/// The app owns credential generation/storage and must supply a high-entropy bearer token.
/// A fresh SDK server handles each HTTP request; initialization is not a global session gate.
/// The immutable catalog is the allowlist for tool dispatch. Restart with a new instance to
/// change credentials or the catalog.
///
/// Each connection serves one request and closes. An `initialize` response carries an
/// `Mcp-Session-Id` that only names the client (`ClientSessions`); nothing requires it.
/// Limits are 1 MiB of body, 16 KiB of headers,
/// 32 connections, and 16 concurrent requests; read/processing/write deadlines are 10/30/5 seconds.
/// Responses are limited to 4 MiB. No browser origins, streaming, or HTTP sessions are supported.
public actor LocalMCPServer {
    public typealias ToolHandler =
        @Sendable (String, [String: MCPValue]) async throws -> MCPToolResult

    /// Optional draft MCP Events support for a separately authenticated catalog.
    /// No event methods or capabilities are installed unless a handler is supplied.
    public typealias EventHandler =
        @Sendable (String, [String: MCPValue]) async -> MCPEventReply

    private enum State {
        case stopped
        case starting(UUID, Task<HTTPListener, any Error>)
        case running(UUID, HTTPListener)
        case stopping(UUID, Task<Void, Never>)
    }

    private let configuration: ServerConfiguration
    private var state = State.stopped

    var activeConnections: Int {
        if case .running(_, let listener) = state { return listener.connectionCount }
        return 0
    }

    /// `callTool` must validate its arguments and runtime access policy. Expected tool failures
    /// should be returned with `isError: true`; thrown errors are replaced with a generic MCP error.
    /// Cancellation is cooperative: check `Task.checkCancellation()` before actor-isolated
    /// mutations, and do not detach work that should end when the endpoint is disabled.
    /// `callTool` can read `MCPClient.name`, the name the calling client gave
    /// when it initialized (see `ClientSessions`).
    public init(
        port: UInt16,
        token: String,
        tools: [MCPTool],
        version: String,
        events: EventHandler? = nil,
        callTool: @escaping ToolHandler
    ) {
        configuration = ServerConfiguration(
            port: port, token: token, tools: tools, version: version,
            limits: TransportLimits(), events: events, callTool: callTool
        )
    }

    init(
        port: UInt16,
        token: String,
        tools: [MCPTool],
        version: String,
        limits: TransportLimits,
        events: EventHandler? = nil,
        callTool: @escaping ToolHandler
    ) {
        configuration = ServerConfiguration(
            port: port, token: token, tools: tools, version: version,
            limits: limits, events: events, callTool: callTool
        )
    }

    /// Starts listening, or returns the existing port. Concurrent starts share a single bind.
    /// A concurrent `stop()` cancels that generation and waits for its complete cleanup.
    public func start() async throws -> UInt16 {
        try Task.checkCancellation()
        switch state {
        case .running(_, let listener):
            return listener.port
        case .starting(let id, let task):
            return try await finishStarting(id: id, task: task)
        case .stopping(let id, let task):
            await task.value
            if case .stopping(id, _) = state {
                state = .stopped
            }
            return try await start()
        case .stopped:
            try configuration.validate()
            let id = UUID()
            let configuration = configuration
            let task = Task.detached {
                try await HTTPListener.bind(configuration: configuration)
            }
            state = .starting(id, task)
            return try await finishStarting(id: id, task: task)
        }
    }

    /// Immediately closes the listener and accepted connections, and cancels SDK/tool work.
    /// Safe after a failed or partial start, and safe to call repeatedly or concurrently.
    /// An adapter that ignores Swift task cancellation cannot be forcibly interrupted.
    public func stop() async {
        let id: UUID
        let task: Task<Void, Never>
        switch state {
        case .stopped:
            return
        case .stopping(_, let existing):
            await existing.value
            return
        case .running(let generation, let listener):
            id = generation
            task = Task { await listener.stop() }
        case .starting(let generation, let startup):
            id = generation
            startup.cancel()
            task = Task {
                // Binding owns failure cleanup; the awaiting start receives the original error.
                if case .success(let listener) = await startup.result {
                    await listener.stop()
                }
            }
        }
        state = .stopping(id, task)
        await task.value
        if case .stopping(id, _) = state {
            state = .stopped
        }
    }

    private func finishStarting(
        id: UUID, task: Task<HTTPListener, any Error>
    ) async throws -> UInt16 {
        do {
            let listener = try await task.value
            switch state {
            case .starting(id, _):
                if Task.isCancelled {
                    await stop()
                    throw CancellationError()
                }
                state = .running(id, listener)
                return listener.port
            case .running(id, _):
                try Task.checkCancellation()
                return listener.port
            default:
                // The stop task owns this listener even if bind completed before cancellation.
                throw CancellationError()
            }
        } catch {
            if case .starting(id, _) = state {
                state = .stopped
            }
            throw error
        }
    }
}

public enum LocalMCPServerError: Error, Sendable, Equatable, LocalizedError {
    case invalidToken
    case invalidToolCatalog
    case unavailablePort

    public var errorDescription: String? {
        switch self {
        case .invalidToken:
            return "A nonempty, header-safe bearer token is required."
        case .invalidToolCatalog:
            return "The MCP catalog must contain unique, valid tool names."
        case .unavailablePort:
            return "The MCP listener did not acquire a loopback port."
        }
    }
}

struct ServerConfiguration: Sendable {
    let port: UInt16
    let token: String
    let tools: [MCPTool]
    let version: String
    let limits: TransportLimits
    let events: LocalMCPServer.EventHandler?
    let callTool: LocalMCPServer.ToolHandler
    let sessions = ClientSessions()

    func validate() throws {
        let tokenBytes = Array(token.utf8)
        let bearerCharacters = Set(
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~+/=".utf8
        )
        guard !tokenBytes.isEmpty, tokenBytes.count <= 1024,
            tokenBytes.allSatisfy({ bearerCharacters.contains($0) })
        else {
            throw LocalMCPServerError.invalidToken
        }
        let nameCharacters = Set(
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-.".utf8
        )
        guard Set(tools.map(\.name)).count == tools.count,
            tools.allSatisfy({
                !$0.name.isEmpty && $0.name.utf8.count <= 128
                    && $0.name.utf8.allSatisfy { nameCharacters.contains($0) }
            })
        else {
            throw LocalMCPServerError.invalidToolCatalog
        }
    }
}

/// The client making the current tool call, for the app to say which agent
/// made a change. Set around each `callTool`; nil when the client didn't
/// send the session it was given (or the server restarted since).
public enum MCPClient {
    @TaskLocal public static var name: String?
}

/// Each client's name, by the `Mcp-Session-Id` the server gives it in the
/// response to its `initialize` (Streamable HTTP's optional session). Clients
/// send it back with every request, so two agents connected at once are told
/// apart. It only names the caller: a request without one, or with one this
/// server no longer knows, is served as before, so requests stay stateless.
final class ClientSessions: @unchecked Sendable {
    private let lock = NSLock()
    private var names: [String: String] = [:]
    private var order: [String] = []
    private let limit = 256

    /// A new session for `name`, the oldest forgotten past `limit`.
    func register(_ name: String) -> String {
        let id = UUID().uuidString
        lock.withLock {
            names[id] = String(name.prefix(200))
            order.append(id)
            if order.count > limit { names.removeValue(forKey: order.removeFirst()) }
        }
        return id
    }

    func name(for session: String?) -> String? {
        guard let session else { return nil }
        return lock.withLock { names[session] }
    }
}
