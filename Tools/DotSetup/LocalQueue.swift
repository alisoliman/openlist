//
//  LocalQueue.swift
//  Openlist Dot Setup
//

import Foundation

/// A one-session bridge to Openlist's private Mac queue. Never execute a
/// command or accept a different destination supplied by the clipboard.
nonisolated struct LocalQueue: Sendable {
    let endpoint: URL
    private let token: String

    init?(_ configuration: String) {
        #if DOT_SETUP_CHECKS
        guard let port = UInt16(ProcessInfo.processInfo.environment["OPENLIST_TEST_PORT"] ?? ""), port > 1024 else { return nil }
        self.init(configuration, allowed: ["http://127.0.0.1:\(port)/mcp"])
        #else
        self.init(configuration, allowed: ["http://127.0.0.1:45875/mcp", "http://127.0.0.1:45876/mcp"])
        #endif
    }

    #if HANDOFF_TRANSPORT_CHECKS
    init?(_ configuration: String, testPort: UInt16) {
        self.init(configuration, allowed: ["http://127.0.0.1:\(testPort)/mcp"])
    }
    #endif

    private init?(_ configuration: String, allowed: Set<String>) {
        struct Config: Decodable {
            struct Entry: Decodable { let env: [String: String] }
            let mcpServers: [String: Entry]
        }
        guard configuration.utf8.count < 8192,
              let parsed = try? JSONDecoder().decode(Config.self, from: Data(configuration.utf8)),
              parsed.mcpServers.count == 1, let fields = parsed.mcpServers["openlist-handoffs"]?.env,
              fields.count == 2, let target = fields["OPENLIST_MCP_URL"],
              allowed.contains(target),
              let endpoint = URL(string: target), let value = fields["OPENLIST_MCP_TOKEN"],
              let decoded = Data(base64Encoded: value), decoded.count == 32, decoded.base64EncodedString() == value
        else { return nil }
        self.endpoint = endpoint
        token = value
    }

    var authorization: String { "Bearer " + token }

    private func request(_ body: String) -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(body.utf8)
        return request
    }

    /// Check only the catalog, never call a tool or read an assignment.
    func verify() async throws {
        let request = request(#"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}"#)
        let data = try await LocalQueue.fetch(request)
        struct Catalog: Decodable {
            struct Result: Decodable {
                struct Tool: Decodable { let name: String }
                let tools: [Tool]
                let nextCursor: String?
            }
            let result: Result
        }
        let expected = ["list_handoffs", "claim_handoff", "ask_handoff", "return_handoff"]
        guard let catalog = try? JSONDecoder().decode(Catalog.self, from: data),
              catalog.result.nextCursor == nil, catalog.result.tools.count == expected.count,
              Set(catalog.result.tools.map(\.name)) == Set(expected) else { throw ConnectionError.queue }
    }

    struct Activity: Decodable, Equatable, Sendable {
        let running: Bool
        let subscribed: Bool
    }

    /// A single authenticated response from the private server. It contains
    /// two flags, no handoff IDs, titles, instructions or answers. Revoking
    /// the queue closes this stream and tears down the bridge.
    func watch(_ changed: @escaping @MainActor @Sendable (Activity) -> Void) async throws {
        var request = request(#"{"jsonrpc":"2.0","id":2,"method":"events/stream","params":{"name":"handoff.activity","arguments":{},"cursor":null}}"#)
        request.timeoutInterval = 75
        let session = Self.makeSession(timeout: 7 * 86_400)
        defer { session.invalidateAndCancel() }
        let (body, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.mimeType == "text/event-stream" else {
            throw ConnectionError.events
        }
        try await withTaskCancellationHandler {
            var active = false
            for try await line in body.lines {
                try Task.checkCancellation()
                guard line.utf8.count <= 16_384 else { throw ConnectionError.queue }
                guard line.hasPrefix("data:") else { continue }
                let raw = Data(line.dropFirst(5).utf8)
                guard let value = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
                      value["jsonrpc"] as? String == "2.0", let fields = value["params"] as? [String: Any],
                      let meta = fields["_meta"] as? [String: Any],
                      meta["io.modelcontextprotocol/subscriptionId"] as? Int == 2 else { throw ConnectionError.queue }
                switch value["method"] as? String {
                case "notifications/events/active": active = true
                case "notifications/events/heartbeat": continue
                case "notifications/events/event":
                    guard active, fields["name"] as? String == "handoff.activity",
                          let data = fields["data"] as? [String: Any] else { throw ConnectionError.queue }
                    let state = try JSONDecoder().decode(Activity.self, from: JSONSerialization.data(withJSONObject: data))
                    await changed(state)
                default: throw ConnectionError.queue
                }
            }
        } onCancel: { [task = body.task] in task.cancel() }
        throw ConnectionError.queue
    }

    static func fetch(_ request: URLRequest) async throws -> Data {
        guard request.url?.host == "127.0.0.1", request.url?.scheme == "http" else { throw ConnectionError.queue }
        let (body, response) = try await session.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ConnectionError.queue }
        var data = Data()
        for try await byte in body {
            guard data.count < 256 * 1024 else { throw ConnectionError.queue }
            data.append(byte)
        }
        return data
    }

    private final class LocalOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session = makeSession(timeout: 10)

    private static func makeSession(timeout: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForResource = timeout
        return URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
    }
}

nonisolated enum ConnectionError: Error, LocalizedError {
    case client, queue, events, settings, start, unavailable
    var errorDescription: String? {
        switch self {
        case .client: "Install OpenAI’s Homebrew tunnel client 0.0.23 on Apple silicon. This build checks the executable before passing it any credentials."
        case .queue: "Openlist’s private queue isn’t available. Turn on My dot and copy the JSON configuration again."
        case .events: "This queue doesn’t support live updates. Update Openlist and copy the private queue configuration again."
        case .settings: "Use a tunnel ID and a restricted Platform runtime key. Admin keys aren’t supported."
        case .start: "The tunnel client couldn’t start. Check the tunnel ID, the key’s Tunnels Read and Use permissions, and your network."
        case .unavailable: "The client lost its connection. Check your network and the tunnel permissions, then reconnect."
        }
    }
}
