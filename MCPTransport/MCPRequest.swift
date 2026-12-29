import Foundation
import MCP

/// SDK response routing and initialization state are local to exactly one HTTP request.
actor MCPRequest {
    private let configuration: ServerConfiguration
    private let registry: ConnectionRegistry
    private let server: Server
    private let transport = StatelessHTTPServerTransport(
        validators: RequestValidation.sdkValidators
    )
    private var cancelled = false
    private var toolTask: Task<MCPToolResult, any Error>?
    private var eventTask: Task<MCPEventReply, Never>?
    private var stream: MCPEventStream?
    enum Response: Sendable {
        case http(HTTPResponse)
        case events(MCPValue, MCPEventStream)
    }
    private var responseFinished = false
    /// The calling client's name, from the session its request carries.
    private var clientName: String?
    private var responseWaiters: [CheckedContinuation<Void, Never>] = []

    init(configuration: ServerConfiguration, registry: ConnectionRegistry) {
        self.configuration = configuration
        self.registry = registry
        let enabled = configuration.events != nil
        server = Server(
            name: "Openlist", version: configuration.version,
            capabilities: .init(tools: .init(), extensions: enabled ? [MCPEventRequest.identifier: .object([:])] : nil),
            configuration: enabled ? .default : .handshake
        )
    }

    func respond(to request: HTTPRequest) async -> Response {
        var initializingClient: String?
        if let error = RequestValidation.envelope(request, initializingClient: &initializingClient, events: configuration.events != nil) {
            return .http(error)
        }
        if let events = configuration.events, let body = request.body,
           let call = MCPEventRequest(body) {
            // A heartbeat is a client hint. Grant a fixed 30 s interval on
            // this server, never a caller-controlled high-frequency timer.
            if call.method == "events/stream", let hint = call.params["heartbeatMs"] {
                guard case .int(let milliseconds) = hint, milliseconds >= 0 else {
                    return .http(call.response(.invalidParams, serverVersion: configuration.version))
                }
            }
            let task = Task {
                guard !Task.isCancelled, !cancelled, !registry.isStopping else { return MCPEventReply.cancelled }
                return await events(call.method, call.params)
            }
            eventTask = task
            defer { eventTask = nil }
            let reply = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            guard !Task.isCancelled, !cancelled, !registry.isStopping else {
                if case .stream(let stream) = reply { stream.close() }
                return .http(.error(statusCode: 503, .internalError("MCP endpoint is stopping")))
            }
            if call.method == "events/stream", case .stream(let stream) = reply {
                self.stream = stream
                return .events(call.id, stream)
            }
            return .http(call.response(reply, serverVersion: configuration.version))
        }
        return .http(await ordinaryResponse(to: request, initializingClient: initializingClient))
    }

    private func ordinaryResponse(to request: HTTPRequest, initializingClient: String?) async -> HTTPResponse {
        let tools = configuration.tools
        clientName = configuration.sessions.name(for: request.headers["mcp-session-id"])
        let stateless = request.headers["mcp-protocol-version"] == MCPEventRequest.version
        let onCatalogRead = clientName != nil || stateless ? configuration.onCatalogRead : nil
        await server.setHandler(for: ListTools.self) { parameters, _ in
            guard parameters.cursor == nil else {
                throw MCPError.invalidParams("The tool catalog does not use pagination")
            }
            await onCatalogRead?()
            return .init(tools: tools)
        }
        await server.setHandler(for: CallTool.self) { [weak self] parameters, _ in
            guard let self else { throw CancellationError() }
            return try await self.invoke(parameters)
        }
        do {
            try await server.start(transport: transport)
            var request = request
            if initializingClient != nil {
                // Initialize negotiates in the body. An unknown header would select the SDK's stateless protocol.
                var headers = request.headers
                headers.removeValue(forKey: "mcp-protocol-version")
                request = HTTPRequest(method: request.method, headers: headers, body: request.body, path: request.path)
            }
            var response = await transport.handleRequest(request)
            await cancel()
            if response.statusCode == 200 {
                if let initializingClient {
                    response.headers["Mcp-Session-Id"] = configuration.sessions.register(initializingClient)
                }
                if configuration.events != nil,
                   initializingClient != nil || (stateless && request.headers["mcp-method"] == DiscoverServer.name) {
                    response.advertiseEvents()
                }
            }
            return response
        } catch {
            await cancel()
            return .error(statusCode: 500, .internalError("Unable to process MCP request"))
        }
    }

    func cancel() async {
        cancelled = true
        toolTask?.cancel()
        eventTask?.cancel()
        stream?.close()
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
}
