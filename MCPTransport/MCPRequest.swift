import Foundation
import MCP

/// SDK response routing and initialization state are local to exactly one HTTP request.
actor MCPRequest {
    private let configuration: ServerConfiguration
    private let registry: ConnectionRegistry
    private let server: Server
    private let transport = StatelessHTTPServerTransport(
        validationPipeline: RequestValidation.sdkPipeline
    )
    private var cancelled = false
    private var toolTask: Task<MCPToolResult, any Error>?
    private var eventTask: Task<MCPEventReply, Never>?
    private var responseFinished = false
    /// The calling client's name, from the session its request carries.
    private var clientName: String?
    /// The session an `initialize` in this request was given.
    private var issuedSession: String?
    private var responseWaiters: [CheckedContinuation<Void, Never>] = []

    init(configuration: ServerConfiguration, registry: ConnectionRegistry) {
        self.configuration = configuration
        self.registry = registry
        server = Server(
            name: "Openlist", version: configuration.version,
            capabilities: .init(tools: .init()),
            configuration: .default
        )
    }

    func respond(to request: HTTPRequest) async -> HTTPResponse {
        guard !cancelled, !registry.isStopping else { return unavailable() }
        if let error = RequestValidation.envelope(request) {
            return error
        }
        if let events = configuration.events, let body = request.body,
           let call = MCPEventRequest(body) {
            let task = Task {
                guard !Task.isCancelled else { return MCPEventReply.cancelled }
                return await events(call.method, call.params)
            }
            eventTask = task
            defer { eventTask = nil }
            let reply = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            guard !cancelled, !registry.isStopping else { return unavailable() }
            return call.response(reply)
        }
        let tools = configuration.tools
        clientName = configuration.sessions.name(for: request.headers["mcp-session-id"])
        await server.withMethodHandler(ListTools.self) { parameters in
            guard parameters.cursor == nil else {
                throw MCPError.invalidParams("The tool catalog does not use pagination")
            }
            return .init(tools: tools)
        }
        await server.withMethodHandler(CallTool.self) { [weak self] parameters in
            guard let self else { throw CancellationError() }
            return try await self.invoke(parameters)
        }
        do {
            guard !cancelled, !registry.isStopping else { return unavailable() }
            let sessions = configuration.sessions
            try await server.start(transport: transport, initializeHook: { @Sendable [weak self] info, _ in
                await self?.issue(sessions.register(info.name))
            })
            guard !cancelled, !registry.isStopping else {
                await cancel()
                return unavailable()
            }
            let response = await transport.handleRequest(request)
            await cancel()
            guard let issuedSession else { return response }
            let initialized = configuration.events == nil ? response : response.advertisingEvents()
            return initialized.adding(header: "Mcp-Session-Id", value: issuedSession)
        } catch {
            await cancel()
            return .error(statusCode: 500, .internalError("Unable to process MCP request"))
        }
    }

    private func issue(_ session: String) { issuedSession = session }

    func cancel() async {
        cancelled = true
        toolTask?.cancel()
        eventTask?.cancel()
        // SDK stop does not cancel its inbound handler tasks. Cancel the adapter explicitly,
        // and disconnect to resume the stateless transport's response continuation.
        await transport.disconnect()
        await server.stop()
    }

    func waitForToolCompletion() async {
        if let task = eventTask { _ = await task.value }
        if let task = toolTask {
            _ = await task.result
        }
    }

    func finishResponse() {
        responseFinished = true
        for waiter in responseWaiters { waiter.resume() }
        responseWaiters.removeAll()
    }

    func waitForResponse() async {
        guard !responseFinished else { return }
        await withCheckedContinuation { responseWaiters.append($0) }
    }

    private func invoke(_ parameters: CallTool.Parameters) async throws -> MCPToolResult {
        guard !cancelled, !registry.isStopping else { throw CancellationError() }
        guard configuration.tools.contains(where: { $0.name == parameters.name }) else {
            throw MCPError.invalidParams("Unknown tool")
        }
        let callTool = configuration.callTool
        let client = clientName
        let task = Task {
            try Task.checkCancellation()
            do {
                return try await MCPClient.$name.withValue(client) {
                    try await callTool(parameters.name, parameters.arguments ?? [:])
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw MCPError.internalError("Tool execution failed")
            }
        }
        toolTask = task
        defer { toolTask = nil }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func unavailable() -> HTTPResponse {
        .error(statusCode: 503, .internalError("MCP endpoint is stopping"))
    }
}

extension HTTPResponse {
    /// The same response with one more header.
    func adding(header name: String, value: String) -> HTTPResponse {
        switch self {
        case .accepted(var headers): headers[name] = value; return .accepted(headers: headers)
        case .ok(var headers): headers[name] = value; return .ok(headers: headers)
        case .data(let data, var headers): headers[name] = value; return .data(data, headers: headers)
        case .stream(let stream, var headers): headers[name] = value; return .stream(stream, headers: headers)
        case .error: return self
        }
    }
}
