import Darwin
import Foundation

private enum Limits {
    static let inputBytes = 1_048_576
    static let responseBytes = 4_194_304
    static let requestTimeout: TimeInterval = 35
    static let resourceTimeout: TimeInterval = 40
}

private struct LauncherError: Error {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}

private struct Configuration {
    #if OPENLIST_DEV
    static let defaultURL = "http://127.0.0.1:45874/mcp"
    #else
    static let defaultURL = "http://127.0.0.1:45873/mcp"
    #endif

    let url: URL
    let token: String

    init(environment: [String: String]) throws {
        let address = environment["OPENLIST_MCP_URL"] ?? Self.defaultURL
        guard address.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }),
              let components = URLComponents(string: address),
              components.scheme?.lowercased() == "http",
              let host = components.percentEncodedHost?.lowercased(),
              host == "127.0.0.1" || host == "localhost",
              let port = components.port, (1...65535).contains(port),
              components.percentEncodedPath == "/mcp",
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              let url = URL(string: "http://127.0.0.1:\(port)/mcp") else {
            throw LauncherError(
                "Invalid OPENLIST_MCP_URL. Use http://127.0.0.1:PORT/mcp or http://localhost:PORT/mcp with an explicit port (1-65535)."
            )
        }
        guard let token = environment["OPENLIST_MCP_TOKEN"], !token.isEmpty,
              token.utf8.count <= 4096,
              token.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }) else {
            throw LauncherError(
                "OPENLIST_MCP_TOKEN is required and must contain only non-whitespace printable ASCII (at most 4096 bytes). Copy fresh client configuration from Openlist."
            )
        }
        // Pin localhost to IPv4 loopback rather than trusting DNS or a hosts-file override.
        self.url = url
        self.token = token
    }
}

private struct InputReader {
    private var buffered = Data()
    private var reachedEOF = false

    mutating func next() throws -> Data? {
        while true {
            if let newline = buffered.firstIndex(of: 0x0A) {
                let count = buffered.distance(from: buffered.startIndex, to: newline)
                guard count <= Limits.inputBytes else { throw oversizedInput() }
                let line = Data(buffered[..<newline])
                buffered.removeSubrange(...newline)
                if !isBlank(line) { return line }
                continue
            }
            guard buffered.count <= Limits.inputBytes else { throw oversizedInput() }
            if reachedEOF {
                let line = buffered
                buffered = Data()
                return isBlank(line) ? nil : line
            }
            var chunk = [UInt8](repeating: 0, count: 16_384)
            let count = chunk.withUnsafeMutableBytes {
                Darwin.read(STDIN_FILENO, $0.baseAddress, $0.count)
            }
            if count < 0 {
                if errno == EINTR { continue }
                throw LauncherError("Could not read MCP input from stdin.")
            }
            if count == 0 {
                reachedEOF = true
            } else {
                buffered.append(contentsOf: chunk.prefix(count))
            }
        }
    }

    private func isBlank(_ data: Data) -> Bool {
        data.allSatisfy { $0 == 0x20 || $0 == 0x09 || $0 == 0x0D }
    }

    private func oversizedInput() -> LauncherError {
        LauncherError("MCP input exceeds the 1 MiB limit per newline-delimited message.")
    }
}

private enum RPCID: Hashable, Sendable {
    case string(String)
    case number(NSNumber)
    case null

    init?(_ value: Any) {
        if let value = value as? String {
            self = .string(value)
        } else if let value = value as? NSNumber,
                  CFGetTypeID(value) != CFBooleanGetTypeID(),
                  value.doubleValue.isFinite {
            self = .number(value)
        } else if value is NSNull {
            self = .null
        } else {
            return nil
        }
    }

    func streamError(_ message: String) throws -> Data {
        let identifier: Any = switch self {
        case .string(let value): value
        case .number(let value): value
        case .null: NSNull()
        }
        var line = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": identifier,
            "error": ["code": -32603, "message": message] as [String: Any],
        ])
        line.append(10)
        return line
    }
}

private struct RPCRequest {
    let data: Data
    let method: String
    let id: RPCID?
    static let statelessVersion = "2026-07-28"
    let stateless: Bool
    let routingName: String?

    init(data: Data) throws {
        guard String(data: data, encoding: .utf8) != nil,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["jsonrpc"] as? String == "2.0",
              let method = object["method"] as? String, !method.isEmpty else {
            throw LauncherError("Invalid MCP input. Expected one UTF-8 JSON-RPC 2.0 request or notification per line.")
        }
        if let params = object["params"], !(params is [String: Any]) && !(params is [Any]) {
            throw LauncherError("Invalid MCP input: JSON-RPC params must be an object or array.")
        }
        if let value = object["id"] {
            guard let id = RPCID(value) else {
                throw LauncherError("Invalid MCP input: a JSON-RPC id must be a string, number, or null.")
            }
            self.id = id
        } else {
            self.id = nil
        }
        self.data = data
        self.method = method
        let params = object["params"] as? [String: Any]
        let meta = params?["_meta"] as? [String: Any]
        stateless = meta?["io.modelcontextprotocol/protocolVersion"] as? String == Self.statelessVersion
        // Openlist's method, tool and event names are short ASCII identifiers.
        // Never turn arbitrary stdio input into HTTP headers.
        func valid(_ name: String) -> Bool {
            !name.isEmpty && name.utf8.count <= 256 && name.utf8.allSatisfy { (33...126).contains($0) && $0 != 44 }
        }
        if stateless && !valid(method) { throw LauncherError("Invalid MCP method header.") }
        if stateless, method == "tools/call" || method.hasPrefix("events/") && method != "events/list",
           let name = params?["name"] as? String {
            guard valid(name) else { throw LauncherError("Invalid MCP name header.") }
            routingName = name
        } else {
            routingName = nil
        }
    }

    func response(_ data: Data) throws -> (line: Data, protocolVersion: String?) {
        guard let id,
              String(data: data, encoding: .utf8) != nil,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["jsonrpc"] as? String == "2.0",
              let responseID = object["id"].flatMap(RPCID.init), responseID == id,
              (object["result"] != nil) != (object["error"] != nil) else {
            throw LauncherError("Openlist returned an invalid or mismatched JSON-RPC response.")
        }
        if let error = object["error"] {
            guard let error = error as? [String: Any],
                  let code = error["code"] as? NSNumber,
                  CFGetTypeID(code) != CFBooleanGetTypeID(),
                  code.doubleValue.isFinite,
                  code.doubleValue.rounded(.towardZero) == code.doubleValue,
                  error["message"] is String else {
                throw LauncherError("Openlist returned an invalid JSON-RPC error response.")
            }
        }
        var version: String?
        if method == "initialize", object["result"] != nil {
            guard let result = object["result"] as? [String: Any],
                  let negotiated = result["protocolVersion"] as? String,
                  negotiated.utf8.count == 10,
                  negotiated.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else {
                throw LauncherError("Openlist returned an invalid MCP protocol version during initialization.")
            }
            version = negotiated
        }
        guard var line = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]) else {
            throw LauncherError("Openlist returned a response that could not be encoded as JSON.")
        }
        line.append(0x0A)
        return (line, version)
    }
}

// URLSession callbacks run on a separate serial queue. All shared response state is
// locked; the CLI thread waits for completion without blocking that callback queue.
private final class HTTPExchange: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let isNotification: Bool
    private let lock = NSLock()
    private let completed = DispatchSemaphore(value: 0)
    private var body = Data()
    private var failure: LauncherError?
    private var receivedResponse = false
    /// The `Mcp-Session-Id` Openlist gave, which names this client to it.
    private var sessionID: String?

    init(isNotification: Bool) {
        self.isNotification = isNotification
    }

    static func makeRequest(_ request: RPCRequest, configuration: Configuration, protocolVersion: String?,
                            sessionID: String?) -> URLRequest {
        var httpRequest = URLRequest(url: configuration.url)
        httpRequest.httpMethod = "POST"
        httpRequest.httpBody = request.data
        httpRequest.timeoutInterval = Limits.requestTimeout
        httpRequest.httpShouldHandleCookies = false
        httpRequest.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        httpRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        httpRequest.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if request.stateless {
            httpRequest.setValue(RPCRequest.statelessVersion, forHTTPHeaderField: "MCP-Protocol-Version")
            httpRequest.setValue(request.method, forHTTPHeaderField: "Mcp-Method")
            httpRequest.setValue(request.routingName, forHTTPHeaderField: "Mcp-Name")
        } else {
            if let protocolVersion {
                httpRequest.setValue(protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version")
            }
            if let sessionID {
                httpRequest.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
            }
        }
        return httpRequest
    }

    static func settings() -> URLSessionConfiguration {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = Limits.requestTimeout
        settings.timeoutIntervalForResource = Limits.resourceTimeout
        settings.waitsForConnectivity = false
        settings.urlCache = nil
        settings.requestCachePolicy = .reloadIgnoringLocalCacheData
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.urlCredentialStorage = nil
        settings.connectionProxyDictionary = [:]
        return settings
    }

    /// The response body, and the session the response named, if any.
    static func post(_ request: RPCRequest, configuration: Configuration, protocolVersion: String?,
                     sessionID: String?) throws -> (body: Data, sessionID: String?) {
        let httpRequest = makeRequest(request, configuration: configuration, protocolVersion: protocolVersion, sessionID: sessionID)
        let settings = settings()
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let exchange = HTTPExchange(isNotification: request.id == nil)
        let session = URLSession(configuration: settings, delegate: exchange, delegateQueue: queue)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: httpRequest)
        task.resume()
        guard exchange.completed.wait(timeout: .now() + Limits.resourceTimeout) == .success else {
            task.cancel()
            throw LauncherError("Openlist did not complete the MCP request within 40 seconds. The request was not retried; its outcome may be unknown.")
        }
        return try exchange.lock.withLock {
            if let failure = exchange.failure { throw failure }
            guard exchange.receivedResponse else {
                throw LauncherError("Openlist did not return an HTTP response.")
            }
            return (exchange.body, exchange.sessionID)
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        lock.withLock {
            failure = LauncherError("Refused an HTTP redirect. The MCP token is only sent directly to the configured loopback endpoint.")
        }
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        lock.withLock {
            failure = LauncherError("Openlist rejected MCP authentication.")
        }
        completionHandler(.cancelAuthenticationChallenge, nil)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let accept = lock.withLock {
            guard failure == nil else { return false }
            guard let response = response as? HTTPURLResponse else {
                failure = LauncherError("Openlist returned a non-HTTP MCP response.")
                return false
            }
            receivedResponse = true
            if let session = response.value(forHTTPHeaderField: "Mcp-Session-Id"), !session.isEmpty, session.utf8.count <= 128,
               session.unicodeScalars.allSatisfy({ (0x21...0x7E).contains($0.value) }) {
                sessionID = session
            }
            switch response.statusCode {
            case 401, 403:
                failure = LauncherError("Openlist rejected MCP authentication (HTTP \(response.statusCode)).")
            case 300...399:
                failure = LauncherError("Refused an HTTP redirect from the MCP endpoint.")
            case 404:
                failure = LauncherError("The Openlist MCP endpoint is unavailable (HTTP 404). Check that MCP is enabled and the configured port is correct.")
            case 200 where !isNotification:
                let contentType = response.value(forHTTPHeaderField: "Content-Type")?
                    .split(separator: ";", maxSplits: 1).first?
                    .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if contentType != "application/json" {
                    failure = LauncherError("Openlist returned an unsupported MCP response type. Expected application/json; only events/stream accepts SSE.")
                }
            case 202 where isNotification:
                if response.expectedContentLength > 0 {
                    failure = LauncherError("Openlist returned a body for an MCP notification; expected an empty HTTP 202 response.")
                }
            default:
                failure = LauncherError("Unexpected MCP HTTP status \(response.statusCode). Expected \(isNotification ? "202 for a notification" : "200 with a JSON-RPC response"). The request was not retried.")
            }
            if failure == nil, response.expectedContentLength > Limits.responseBytes {
                failure = LauncherError("Openlist's MCP response exceeds the 4 MiB limit.")
            }
            return failure == nil
        }
        completionHandler(accept ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let cancel = lock.withLock {
            guard failure == nil else { return true }
            if isNotification, !data.isEmpty {
                failure = LauncherError("Openlist returned a body for an MCP notification; expected an empty HTTP 202 response.")
                return true
            }
            guard data.count <= Limits.responseBytes - body.count else {
                failure = LauncherError("Openlist's MCP response exceeds the 4 MiB limit.")
                return true
            }
            body.append(data)
            return false
        }
        if cancel { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.withLock {
            if failure == nil, let error {
                if (error as? URLError)?.code == .timedOut {
                    failure = LauncherError("The Openlist MCP request timed out. The request was not retried; its outcome may be unknown.")
                } else {
                    failure = LauncherError("Cannot complete the local MCP connection. The request was not retried. Its outcome may be unknown.")
                }
            }
        }
        completed.signal()
    }
}

@main
private enum OpenlistMCPLauncher {
    private static let usage = """
    Usage: openlist-mcp [--help]
           openlist-mcp hook --agent claude|codex [--plugin name]
           openlist-mcp handoff --agent claude|codex

    Native stdin/stdout compatibility bridge for Openlist's local MCP server.
    Keep Openlist running. In Openlist > Settings > Agents, choose the matching setup.
      openlist           Enable MCP server. Turn on Share task events to subscribe.
      openlist-handoffs  Turn on My dot. The library server can stay off.
    This helper never starts the app or opens its database.

    Environment:
      OPENLIST_MCP_URL    Optional; default \(Configuration.defaultURL).
                         Only http://127.0.0.1:PORT/mcp or
                         http://localhost:PORT/mcp, with an explicit port.
      OPENLIST_MCP_TOKEN  Required secret from Openlist's copied client config.
                         Non-whitespace printable ASCII, at most 4096 bytes.

    Send one UTF-8 JSON-RPC request or notification per line on stdin.
    Blank lines are ignored. Each response or pushed notification uses one line.
    Input is limited to 1 MiB per message and output to 4 MiB per response.
    Regular requests time out after 40 seconds. Only events/stream accepts SSE.
    Keep stdin open for up to eight live streams. Send notifications/cancelled
    with params.requestId to close one stream. Closing stdin ends them all.
    HTTP redirects are rejected. Fatal errors go to stderr and exit nonzero.
    --help works offline without configuration.

    hook and handoff are what Openlist's plugins for Claude Code and Codex run.
    They work from a folder Openlist shares with them, need no token and use no
    network. hook reads one event on stdin and leaves at most one signal, only
    for a chat that began as a handoff from Openlist. handoff is an MCP server
    on stdio with two tools, which read that one task and report on it.
    """

    static func main() {
        signal(SIGPIPE, SIG_IGN)
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            if arguments == ["--help"] {
                try FileHandle.standardOutput.write(contentsOf: Data((usage + "\n").utf8))
                return
            }
            if arguments.count == 3 || arguments.count == 5 && arguments[0] == "hook" && arguments[3] == "--plugin",
               ["hook", "handoff"].contains(arguments[0]), arguments[1] == "--agent", ["claude", "codex"].contains(arguments[2]) {
                // A check's own folder, in place of the one Openlist shares.
                let folder = ProcessInfo.processInfo.environment["OPENLIST_HANDOFFS_FOLDER"].map {
                    HandoffFolder(root: URL(fileURLWithPath: $0, isDirectory: true))
                } ?? .shared()
                if arguments[0] == "hook" { HandoffHook.run(agent: arguments[2], plugin: arguments.count == 5 ? arguments[4] : nil, folder: folder) }
                else { HandoffServer(agent: arguments[2], folder: folder).run() }
                return
            }
            guard arguments.isEmpty else {
                throw LauncherError("Unsupported arguments. Run openlist-mcp --help for usage.")
            }
            let configuration = try Configuration(environment: ProcessInfo.processInfo.environment)
            var reader = InputReader()
            let streams = EventBridge()
            defer { streams.stop() }
            var protocolVersion: String?
            var sessionID: String?
            while let data = try reader.next() {
                let request = try RPCRequest(data: data)
                if try streams.handle(request, configuration: configuration, protocolVersion: protocolVersion, sessionID: sessionID) { continue }
                let (body, session) = try HTTPExchange.post(request, configuration: configuration,
                                                            protocolVersion: protocolVersion, sessionID: sessionID)
                // The session an initialize response gives names this client in Openlist.
                if request.method == "initialize", let session { sessionID = session }
                if request.id != nil {
                    let response = try request.response(body)
                    if let negotiated = response.protocolVersion { protocolVersion = negotiated }
                    do {
                        try streams.write(response.line)
                    } catch {
                        throw LauncherError("Could not write the MCP response to stdout; the client may have disconnected.")
                    }
                }
            }
        } catch {
            let message = (error as? LauncherError)?.message ?? "The MCP helper could not complete an I/O operation."
            let diagnostic = """
            openlist-mcp: \(message)
            Open Openlist > Settings > Agents and copy fresh configuration. Choose My dot for openlist-handoffs or Local MCP server for library access. Keep Openlist running.

            """
            try? FileHandle.standardError.write(contentsOf: Data(diagnostic.utf8))
            exit(EXIT_FAILURE)
        }
    }
}

/// A live subscription must leave stdin free for cancellation and tool calls.
/// Serialize entire stdout messages with changes to the subscription table,
/// so a cancelled stream can never write over a reused JSON-RPC ID.
private final class EventBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var streams: [RPCID: (UUID, Task<Void, Never>)] = [:]

    private final class Direct: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }

    func write(_ line: Data) throws {
        try lock.withLock { try FileHandle.standardOutput.write(contentsOf: line) }
    }

    func stop() {
        lock.withLock {
            for (_, task) in streams.values { task.cancel() }
            streams.removeAll()
        }
    }

    func handle(_ request: RPCRequest, configuration: Configuration, protocolVersion: String?, sessionID: String?) throws -> Bool {
        if request.method == "notifications/cancelled", request.id == nil,
           let message = try JSONSerialization.jsonObject(with: request.data) as? [String: Any],
           let params = message["params"] as? [String: Any], let id = params["requestId"].flatMap(RPCID.init) {
            return lock.withLock {
                guard let (_, task) = streams.removeValue(forKey: id) else { return false }
                task.cancel()
                return true
            }
        }
        guard request.method == "events/stream", let id = request.id else { return false }
        let http = HTTPExchange.makeRequest(request, configuration: configuration, protocolVersion: protocolVersion, sessionID: sessionID)
        let generation = UUID()
        try lock.withLock {
            guard streams[id] == nil else { throw LauncherError("Duplicate stream ID.") }
            guard streams.count < 8 else {
                try FileHandle.standardOutput.write(contentsOf: id.streamError("Eight event streams are open. Cancel one to subscribe."))
                return
            }
            let task = Task.detached { [weak self] in
                guard let self else { return }
                defer {
                    self.lock.withLock {
                        if self.streams[id]?.0 == generation { self.streams[id] = nil }
                    }
                }
                do {
                    try await Self.read(http, request: request, id: id) { line in
                        try self.lock.withLock {
                            guard self.streams[id]?.0 == generation else { throw CancellationError() }
                            try FileHandle.standardOutput.write(contentsOf: line)
                        }
                    }
                } catch {
                    // Never repeat a request or forward endpoint diagnostics.
                    if !Task.isCancelled, let line = try? id.streamError("Event stream closed") {
                        self.lock.withLock {
                            if self.streams[id]?.0 == generation { try? FileHandle.standardOutput.write(contentsOf: line) }
                        }
                    }
                }
            }
            streams[id] = (generation, task)
        }
        return true
    }

    private static func read(_ http: URLRequest, request: RPCRequest, id: RPCID, send: (Data) throws -> Void) async throws {
        var http = http
        http.timeoutInterval = 75
        let settings = HTTPExchange.settings()
        settings.timeoutIntervalForResource = 7 * 86_400
        let session = URLSession(configuration: settings, delegate: Direct(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: http)
        let invalid = LauncherError("Invalid event stream.")
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else { throw invalid }
        try await withTaskCancellationHandler {
            var data = Data()
            if response.mimeType == "application/json" {
                for try await byte in bytes {
                    guard data.count < Limits.responseBytes else { throw invalid }
                    data.append(byte)
                }
                try send(request.response(data).line)
                return
            }
            guard response.mimeType == "text/event-stream" else { throw invalid }
            var line = Data()
            for try await byte in bytes {
                guard line.count + data.count < Limits.responseBytes else { throw invalid }
                guard byte == 10 else { line.append(byte); continue }
                if line.last == 13 { line.removeLast() }
                defer { line.removeAll(keepingCapacity: true) }
                if line.starts(with: "data:".utf8) {
                    data.append(line.dropFirst(5))
                    data.append(10)
                }
                guard line.isEmpty, !data.isEmpty else { continue }
                guard let message = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      message["jsonrpc"] as? String == "2.0" else { throw invalid }
                if message["id"] != nil {
                    try send(request.response(data).line)
                    return
                }
                guard let method = message["method"] as? String,
                      ["active", "heartbeat", "event", "error", "terminated"].contains(where: { "notifications/events/" + $0 == method }),
                      let params = message["params"] as? [String: Any], let meta = params["_meta"] as? [String: Any],
                      meta["io.modelcontextprotocol/subscriptionId"].flatMap(RPCID.init) == id else { throw invalid }
                var output = try JSONSerialization.data(withJSONObject: message, options: .withoutEscapingSlashes)
                output.append(10)
                try send(output)
                data.removeAll(keepingCapacity: true)
            }
            throw invalid
        } onCancel: { [task = bytes.task] in task.cancel() }
    }
}
