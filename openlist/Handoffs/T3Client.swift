//
//  T3Client.swift
//  openlist
//
//  Openlist's connection to T3 Code on this Mac, which starts Claude Code and
//  Codex in the background. The person approves it once on T3 Code's own page,
//  and it lasts 30 days. Everything stays on 127.0.0.1.
//

import CryptoKit
import Foundation
import Network
import Security

nonisolated struct T3Failure: LocalizedError, Equatable {
    /// T3 Code's own name for the trouble, such as "runtime_mode_escalation_denied".
    var code: String?
    var message: String
    var errorDescription: String? { message }

    static let closed = T3Failure(code: "unreachable", message: "T3 Code isn’t running. Open it and try again.")
    static let signedOut = T3Failure(code: "signed_out", message: "Openlist’s connection to T3 Code has ended. Connect it again in Settings › Agents.")
}

/// What the approval gave Openlist, kept in the Keychain on this Mac.
nonisolated struct T3Credential: Codable, Equatable, Sendable {
    var base: URL
    var clientID: String
    var token: String
    var scope: String
    var expiresAt: Date

    /// Read only can follow a chat, not start one.
    var canStart: Bool { scope.split(separator: " ").contains("orchestration:operate") }
}

@MainActor
protocol T3CredentialStorage {
    func load() -> T3Credential?
    func save(_ credential: T3Credential?) throws
}

@MainActor
final class T3KeychainStorage: T3CredentialStorage {
    private var query: [String: Any] {
        let suffix = ReviewSession.identifier.map { ".review.\($0)" } ?? ""
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "\(Bundle.main.bundleIdentifier ?? "solimanali.openlist").t3\(suffix)",
                kSecAttrAccount as String: "t3-code"]
    }

    func load() -> T3Credential? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(T3Credential.self, from: data)
    }

    func save(_ credential: T3Credential?) throws {
        SecItemDelete(query as CFDictionary)
        guard let credential else { return }
        var item = query
        item[kSecValueData as String] = try JSONEncoder().encode(credential)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecAttrLabel as String] = "Openlist’s connection to T3 Code"
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw T3Failure(message: "Openlist could not keep the connection in your Keychain (status \(status)). Unlock it and try again.")
        }
    }
}

@MainActor
final class T3Client {
    private let storage: any T3CredentialStorage
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 60
        // A redirect would carry the token elsewhere.
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()
    // Long-lived streams must never use up the connections needed to reply or stop.
    private lazy var events: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()
    /// Looked for in the Keychain the first time it's asked for, which is never while the feature is off.
    private(set) lazy var credential = storage.load()
    /// The MCP session, which T3 Code forgets when it restarts.
    private var sessionID: String?
    /// When T3 Code last answered, and how long after that it has to say who it is again. Shorter in checks.
    private var heardAt = Date.distantPast
    var knownFor: TimeInterval = 10
    private var nextID = 0
    /// Where T3 Code listens unless that's taken: then one of the next ports.
    private let ports: [Int]
    static let version = "2025-06-18"

    init(storage: any T3CredentialStorage, ports: [Int] = Array(3773...3782)) {
        self.storage = storage
        self.ports = ports
    }

    /// Signed in, as far as this Mac knows, and not run out.
    func isConnected(at now: Date = .now) -> Bool { credential.map { $0.expiresAt > now } ?? false }

    // MARK: Connecting

    /// Opens T3 Code's page, where the person approves Openlist and chooses
    /// what it may start, and waits for the answer.
    func connect(name: String, open: @escaping @MainActor (URL) -> Void) async throws {
        let base = try await find()
        let callback = try await Callback.start()
        defer { callback.stop() }
        let registered = try await form(base.appending(path: "oauth/mcp/register"), json: [
            "client_name": name, "redirect_uris": ["http://127.0.0.1/callback"], "token_endpoint_auth_method": "none",
        ])
        guard let clientID = registered["client_id"] as? String else { throw T3Failure(message: "T3 Code didn’t accept Openlist. Update T3 Code and try again.") }
        let verifier = Self.random(), state = Self.random()
        let redirect = "http://127.0.0.1:\(callback.port)/callback"
        let resource = base.absoluteString + "/mcp"
        var page = URLComponents(url: base.appending(path: "oauth/mcp/authorize"), resolvingAgainstBaseURL: false)!
        page.queryItems = [
            URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirect), URLQueryItem(name: "code_challenge", value: Self.challenge(verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"), URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "resource", value: resource),
        ]
        open(page.url!)
        let answer = try await callback.answer(within: .seconds(300))
        guard answer["state"] == state, answer["iss"].map({ $0 == base.absoluteString }) ?? true else {
            throw T3Failure(message: "The answer didn’t come from T3 Code. Try connecting again.")
        }
        guard let code = answer["code"] else {
            throw T3Failure(code: answer["error"], message: answer["error"] == "access_denied" ? "Openlist wasn’t approved in T3 Code."
                : "T3 Code couldn’t connect Openlist. Try again.")
        }
        let token = try await form(base.appending(path: "oauth/mcp/token"), fields: [
            "grant_type": "authorization_code", "code": code, "redirect_uri": redirect, "client_id": clientID,
            "code_verifier": verifier, "resource": resource,
        ])
        guard let access = token["access_token"] as? String else { throw T3Failure(message: "T3 Code couldn’t finish connecting. Try again.") }
        let credential = T3Credential(base: base, clientID: clientID, token: access, scope: token["scope"] as? String ?? "",
                                      expiresAt: Date.now.addingTimeInterval((token["expires_in"] as? Double) ?? 30 * 86_400))
        try storage.save(credential)
        self.credential = credential
        sessionID = nil
    }

    /// Ends the connection on both sides.
    func disconnect() async {
        if let credential, await isThere(credential.base) {
            _ = try? await form(credential.base.appending(path: "oauth/mcp/revoke"), fields: ["token": credential.token])
        }
        forget()
    }

    private func forget() {
        try? storage.save(nil)
        credential = nil
        sessionID = nil
    }

    /// The first of the ports with T3 Code on it.
    private func find() async throws -> URL {
        for port in ports {
            let base = URL(string: "http://127.0.0.1:\(port)")!
            if await isThere(base) { return base }
        }
        throw T3Failure.closed
    }

    /// Whether what listens there says it's T3 Code. It's asked before the
    /// token goes out again after a pause, so another program that took the
    /// port meanwhile doesn't get it. A program that lies about it would:
    /// macOS doesn't say who has a port (SECURITY.md).
    private func isThere(_ base: URL) async -> Bool {
        var request = URLRequest(url: base.appending(path: ".well-known/oauth-protected-resource/mcp"))
        request.timeoutInterval = 3
        guard let (data, response) = try? await session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200,
              let facts = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return facts["resource_name"] as? String == "T3 Code"
    }

    // MARK: Calls

    static func isActive(_ status: String) -> Bool { status == "running" || status == "preparing" }

    /// Calls one of T3 Code's tools and returns what it answered.
    @discardableResult
    func call(_ tool: String, _ arguments: [String: Any] = [:]) async throws -> [String: Any] {
        guard isConnected() else { throw T3Failure.signedOut }
        for attempt in 0..<2 {
            if sessionID == nil { try await initialize() }
            let (status, reply) = try await post(["jsonrpc": "2.0", "id": next(), "method": "tools/call",
                                                  "params": ["name": tool, "arguments": arguments]])
            // T3 Code restarted: its sessions went with it.
            if status == 404, attempt == 0 { sessionID = nil; continue }
            return try Self.result(reply, status: status)
        }
        throw T3Failure(message: "T3 Code didn’t answer. Try again.")
    }

    private func initialize() async throws {
        let (status, reply) = try await post(["jsonrpc": "2.0", "id": next(), "method": "initialize", "params": [
            "protocolVersion": Self.version, "capabilities": [String: Any](),
            "clientInfo": ["name": "openlist", "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"],
        ]])
        guard status == 200, reply?["result"] != nil, sessionID != nil else {
            throw T3Failure(message: "T3 Code didn’t let Openlist start. Update T3 Code and try again.")
        }
        _ = try await post(["jsonrpc": "2.0", "method": "notifications/initialized"])
    }

    private func next() -> Int { nextID += 1; return nextID }

    private func authorizedRequest(_ credential: T3Credential) async throws -> URLRequest {
        if Date.now.timeIntervalSince(heardAt) > knownFor {
            guard await isThere(credential.base) else { throw T3Failure.closed }
        }
        try Task.checkCancellation()
        guard self.credential == credential, isConnected() else { throw T3Failure.signedOut }
        var request = URLRequest(url: credential.base.appending(path: "mcp"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(credential.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        return request
    }

    private func post(_ message: [String: Any]) async throws -> (status: Int, reply: [String: Any]?) {
        guard let credential else { throw T3Failure.signedOut }
        var request = try await authorizedRequest(credential)
        if let sessionID {
            request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
            request.setValue(Self.version, forHTTPHeaderField: "MCP-Protocol-Version")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: message)
        let (data, response) = try await send(request)
        try Task.checkCancellation()
        guard self.credential == credential else { throw T3Failure.signedOut }
        heardAt = .now
        if response.statusCode == 401 {
            forget()
            throw T3Failure.signedOut
        }
        if message["method"] as? String == "initialize" { sessionID = response.value(forHTTPHeaderField: "Mcp-Session-Id") }
        return (response.statusCode, Self.message(data, type: response.value(forHTTPHeaderField: "Content-Type") ?? ""))
    }

    /// T3 exposes milestone events over stateless MCP alongside its session-based
    /// tools. Never attach the tools session to a subscription.
    func stream(_ name: T3Event, threads: Set<String>, receive: @escaping @MainActor (T3Event.Signal) -> Void) async throws {
        guard !threads.isEmpty, let credential, isConnected() else { throw T3Failure.signedOut }
        var request = try await authorizedRequest(credential)
        let id = next()
        try name.subscribe(&request, id: id, threads: threads)
        let (bytes, response) = try await events.bytes(for: request)
        defer { bytes.task.cancel() }
        try Task.checkCancellation()
        guard self.credential == credential else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw T3Failure.closed }
        if http.statusCode == 401 { forget(); throw T3Failure.signedOut }
        guard http.statusCode == 200, http.mimeType == "text/event-stream" else {
            throw T3Event.Unavailable()
        }
        try await withTaskCancellationHandler {
            var parser = T3Event.Parser(name: name, id: id, threads: threads)
            for try await byte in bytes {
                let signal = try parser.read(byte)
                guard byte == 10 || byte == 13 else { continue }
                try Task.checkCancellation()
                guard self.credential == credential else { throw CancellationError() }
                guard isConnected() else { throw T3Failure.signedOut }
                if let signal { receive(signal) }
            }
        } onCancel: { [task = bytes.task] in
            task.cancel()
        }
        throw T3Failure.closed
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw T3Failure.closed }
            return (data, response)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is URLError {
            heardAt = .distantPast
            throw T3Failure.closed
        }
    }

    /// A JSON answer, or the last whole message of a stream.
    static func message(_ data: Data, type: String) -> [String: Any]? {
        guard type.contains("text/event-stream") else { return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] }
        let events = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
        return events.compactMap { event -> [String: Any]? in
            let lines = event.split(separator: "\n").filter { $0.hasPrefix("data:") }.map { $0.dropFirst(5).trimmingPrefix(" ") }
            return (try? JSONSerialization.jsonObject(with: Data(lines.joined(separator: "\n").utf8))) as? [String: Any]
        }.last { $0["id"] != nil }
    }

    /// The tool's own data. T3 Code says its refusals in the same place, with a code.
    static func result(_ reply: [String: Any]?, status: Int) throws -> [String: Any] {
        if let error = reply?["error"] as? [String: Any] {
            throw T3Failure(message: "T3 Code refused that: \(error["message"] as? String ?? "no reason given")")
        }
        guard let result = reply?["result"] as? [String: Any] else { throw T3Failure(message: "T3 Code didn’t answer (\(status)). Try again.") }
        let text = ((result["content"] as? [[String: Any]])?.first { $0["type"] as? String == "text" })?["text"] as? String ?? ""
        let fields = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
        if result["isError"] as? Bool == true {
            throw T3Failure(code: fields?["code"] as? String, message: fields?["message"] as? String ?? (text.isEmpty ? "T3 Code had a problem." : text))
        }
        return result["structuredContent"] as? [String: Any] ?? fields ?? [:]
    }

    /// Sends a file T3 Code asked for by its signed address, on this Mac.
    func upload(_ data: Data, to address: String) async throws {
        guard let url = URL(string: address), url.host() == "127.0.0.1", let base = credential?.base, url.port == base.port else {
            throw T3Failure(message: "T3 Code asked for the file somewhere else.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        let (_, response) = try await send(request)
        guard response.statusCode == 204 || response.statusCode == 200 else { throw T3Failure(message: "T3 Code didn’t take the file.") }
    }

    // MARK: Sign-in requests

    private func form(_ url: URL, json: [String: Any]) async throws -> [String: Any] {
        try await form(url, body: JSONSerialization.data(withJSONObject: json), type: "application/json")
    }

    private func form(_ url: URL, fields: [String: String]) async throws -> [String: Any] {
        var parts = URLComponents()
        parts.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        let body = (parts.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
        return try await form(url, body: Data(body.utf8), type: "application/x-www-form-urlencoded")
    }

    private func form(_ url: URL, body: Data, type: String) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let (data, response) = try await send(request)
        let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(response.statusCode) else {
            throw T3Failure(code: fields["error"] as? String, message: "T3 Code couldn’t connect Openlist. Try again.")
        }
        return fields
    }

    private static func random() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    static func challenge(_ verifier: String) -> String { base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private nonisolated final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}

/// The one page T3 Code sends the browser back to, open on this Mac while the
/// person approves Openlist.
private final class Callback {
    let port: UInt16
    private let listener: NWListener
    private let answers: AsyncStream<[String: String]>
    private nonisolated static let queue = DispatchQueue(label: "openlist.t3-callback")

    private init(listener: NWListener, port: UInt16, answers: AsyncStream<[String: String]>) {
        self.listener = listener
        self.port = port
        self.answers = answers
    }

    static func start() async throws -> Callback {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let (answers, found) = AsyncStream<[String: String]>.makeStream()
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            read(connection, Data(), found)
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { ready in
            let once = Once()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: if once.first() { ready.resume(returning: listener.port?.rawValue ?? 0) }
                case .failed(let error): if once.first() { ready.resume(throwing: error) }
                default: break
                }
            }
            listener.start(queue: queue)
        }
        return Callback(listener: listener, port: port, answers: answers)
    }

    func stop() { listener.cancel() }

    func answer(within limit: Duration) async throws -> [String: String] {
        try await withThrowingTaskGroup(of: [String: String]?.self) { group in
            group.addTask { [answers] in
                for await answer in answers { return answer }
                return nil
            }
            group.addTask { try await Task.sleep(for: limit); return nil }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let answer = first else {
                throw T3Failure(code: "timeout", message: "Nobody approved Openlist in T3 Code. Try connecting again.")
            }
            return answer
        }
    }

    private nonisolated final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var isDone = false
        func first() -> Bool { lock.withLock { defer { isDone = true }; return !isDone } }
    }

    private nonisolated static func read(_ connection: NWConnection, _ received: Data, _ found: AsyncStream<[String: String]>.Continuation) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, isComplete, error in
            let whole = received + (data ?? Data())
            guard let head = String(data: whole, encoding: .utf8), head.contains("\r\n\r\n") else {
                if isComplete || error != nil || whole.count > 65_536 { connection.cancel() } else { read(connection, whole, found) }
                return
            }
            let path = head.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            let parts = URLComponents(string: "http://127.0.0.1" + path)
            let isAnswer = head.hasPrefix("GET ") && parts?.path == "/callback"
            let fields = Dictionary((parts?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
            let words = !isAnswer ? "Nothing here." : fields["code"] != nil ? "Openlist is connected to T3 Code. You can close this page." : "Openlist isn’t connected. You can close this page."
            let page = "<!doctype html><meta charset=utf-8><title>Openlist</title><body style=\"font:17px -apple-system;margin:20vh auto;text-align:center\">\(words)"
            let reply = "HTTP/1.1 \(isAnswer ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n\(page)"
            connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            if isAnswer { found.yield(fields) }
        }
    }
}
