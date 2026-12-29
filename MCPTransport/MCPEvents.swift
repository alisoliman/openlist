import Foundation
import MCP
import NIOConcurrencyHelpers

/// A narrow extension for methods not yet modeled by the pinned SDK. Transport
/// authentication, envelope checks, deadlines and shutdown are shared with tools.
public enum MCPEventReply: Sendable {
    case success(MCPValue)
    case stream(MCPEventStream)
    case invalidParams
    case callbackFailed(reason: String)
    case unavailable

    static let cancelled = Self.unavailable
}

/// A single client-owned subscription. The HTTP writer flushes each frame
/// before taking another. Close a slow consumer instead of silently losing
/// events or buffering an unbounded amount of library activity.
public final class MCPEventStream: Sendable {
    private struct Message: Sendable {
        let method: String
        let params: [String: MCPValue]
    }
    private let messages: AsyncStream<Message>
    private let output: AsyncStream<Message>.Continuation
    private let closed = NIOLockedValueBox(false)

    public init(onClose: @escaping @Sendable () -> Void) {
        let (messages, output) = AsyncStream<Message>.makeStream(bufferingPolicy: .bufferingOldest(128))
        self.messages = messages
        self.output = output
        output.onTermination = { _ in onClose() }
    }

    public func send(id: String, name: String, timestamp: Date, data: MCPValue) {
        enqueue(Message(method: "event", params: [
            "eventId": .string(id), "name": .string(name), "timestamp": .string(timestamp.ISO8601Format()),
            "data": data, "cursor": .null,
        ]))
    }

    public func close() {
        closed.withLockedValue { $0 = true }
        output.finish()
    }

    private func enqueue(_ message: Message) {
        if case .dropped = output.yield(message) { close() }
    }

    /// Keepalives are replies on the original request, never a new request.
    func run(id: MCPValue, write: (Data) async -> Bool) async {
        let heartbeat = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                enqueue(Message(method: "heartbeat", params: ["cursor": .null]))
            }
        }
        defer { heartbeat.cancel(); close() }
        func frame(_ fields: [String: MCPValue]) -> Data {
            var bytes = Data("data: ".utf8)
            guard let encoded = try? JSONEncoder().encode(fields) else { return Data() }
            bytes.append(encoded)
            bytes.append(contentsOf: [10, 10])
            return bytes
        }
        func notification(_ message: Message) -> Data {
            var params = message.params
            params["_meta"] = .object(["io.modelcontextprotocol/subscriptionId": id])
            return frame(["jsonrpc": "2.0", "method": .string("notifications/events/" + message.method), "params": .object(params)])
        }
        let active = Message(method: "active", params: ["cursor": .null, "truncated": false, "heartbeatMs": 30_000])
        guard !Task.isCancelled, !closed.withLockedValue({ $0 }), await write(notification(active)) else { return }
        for await message in messages {
            if closed.withLockedValue({ $0 }) { break }
            guard !Task.isCancelled, await write(notification(message)) else { return }
        }
        if !Task.isCancelled {
            _ = await write(frame(["jsonrpc": "2.0", "id": id, "result": [
                "resultType": "complete", "_meta": ["io.modelcontextprotocol/subscriptionId": id],
            ]]))
        }
    }
}

struct MCPEventRequest: Sendable {
    static let methods: Set<String> = ["events/list", "events/subscribe", "events/unsubscribe", "events/stream"]
    static let version = Version.v2026_07_28
    static let identifier = "io.modelcontextprotocol/events"
    let id: MCPValue
    let method: String
    let params: [String: MCPValue]

    init?(_ data: Data) {
        guard let json = try? JSONDecoder().decode([String: MCPValue].self, from: data),
              let id = json["id"], case .string(let name) = json["method"],
              Self.methods.contains(name)
        else { return nil }
        self.id = id
        self.method = name
        if case .object(let params) = json["params"] { self.params = params }
        else { self.params = [:] }
    }

    func response(_ reply: MCPEventReply, serverVersion: String) -> HTTPResponse {
        var fields: [String: MCPValue] = ["jsonrpc": .string("2.0"), "id": id]
        switch reply {
        case .stream(let stream):
            stream.close()
            return .error(statusCode: 500, .internalError("Unexpected event stream"))
        case .success(let value):
            if params["_meta"]?.objectValue?["io.modelcontextprotocol/protocolVersion"] == .string(Self.version),
               case .object(var result) = value {
                result["resultType"] = "complete"
                result["_meta"] = ["io.modelcontextprotocol/serverInfo": ["name": "Openlist", "version": .string(serverVersion)]]
                fields["result"] = .object(result)
            } else {
                fields["result"] = value
            }
        case .invalidParams:
            fields["error"] = .object(["code": .int(-32602), "message": .string("Invalid event parameters")])
        case .callbackFailed(let reason):
            fields["error"] = .object(["code": .int(-32015), "message": .string("CallbackEndpointError"),
                                       "data": .object(["reason": .string(reason)])])
        case .unavailable:
            fields["error"] = .object(["code": .int(-32603), "message": .string("Subscription unavailable")])
        }
        guard let data = try? JSONEncoder().encode(fields) else {
            return .error(statusCode: 500, .internalError("Unable to encode event response"))
        }
        return .data(data, headers: ["Content-Type": "application/json"])
    }
}

extension HTTPResponse {
    /// The SDK advertises the named extension. ChatGPT clients also look
    /// for the original top-level flag on initialize and server/discover.
    mutating func advertiseEvents() {
        guard let data = bodyData,
              var envelope = try? JSONDecoder().decode([String: MCPValue].self, from: data),
              case .object(var result) = envelope["result"], case .object(var features) = result["capabilities"]
        else { return }
        features["events"] = .object([:])
        result["capabilities"] = .object(features)
        envelope["result"] = .object(result)
        guard let encoded = try? JSONEncoder().encode(envelope) else { return }
        body = .data(encoded)
        headers = headers.filter { $0.key.lowercased() != "content-length" }
    }
}
