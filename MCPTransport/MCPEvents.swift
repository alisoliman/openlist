import Foundation
import MCP

/// A narrow extension for methods not yet modeled by the pinned SDK. Transport
/// authentication, envelope checks, deadlines and shutdown are shared with tools.
public enum MCPEventReply: Sendable {
    case success(MCPValue)
    case invalidParams
    case callbackFailed(reason: String)
    case unavailable

    static let cancelled = Self.unavailable
}

struct MCPEventRequest: Sendable {
    let id: MCPValue
    let method: String
    let params: [String: MCPValue]

    init?(_ data: Data) {
        guard let json = try? JSONDecoder().decode([String: MCPValue].self, from: data),
              let id = json["id"], case .string(let name) = json["method"],
              ["events/list", "events/subscribe", "events/unsubscribe"].contains(name)
        else { return nil }
        self.id = id
        self.method = name
        if case .object(let params) = json["params"] { self.params = params }
        else { self.params = [:] }
    }

    func response(_ reply: MCPEventReply) -> HTTPResponse {
        var fields: [String: MCPValue] = ["jsonrpc": .string("2.0"), "id": id]
        switch reply {
        case .success(let value):
            fields["result"] = value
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
    /// Preserve SDK negotiation, IDs, sessions, capabilities and protocol versions.
    func advertisingEvents() -> HTTPResponse {
        guard case .data(let data, let headers) = self,
              var body = try? JSONDecoder().decode([String: MCPValue].self, from: data),
              case .object(var result) = body["result"], case .object(var features) = result["capabilities"]
        else { return self }
        features["events"] = .object([:])
        result["capabilities"] = .object(features)
        body["result"] = .object(result)
        guard let encoded = try? JSONEncoder().encode(body) else { return self }
        return .data(encoded, headers: headers.filter { $0.key.lowercased() != "content-length" })
    }
}
