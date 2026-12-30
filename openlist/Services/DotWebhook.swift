//
//  DotWebhook.swift
//  openlist
//

import Foundation
import CryptoKit

/// Signed OpenAI webhook delivery. The private Dots server accepts only its
/// default event. The library server supplies its own validated name and scope.
nonisolated struct DotSubscription: Codable, Equatable, Sendable {
    static let event = "handoff.requested"
    static var catalog: [String: Any] {
        ["events": [[
            "name": event,
            "description": "A new Openlist request was explicitly assigned to this dot.",
            "delivery": ["webhook"],
            "inputSchema": ["type": "object", "properties": [String: String](), "additionalProperties": false] as [String: Any],
            "payloadSchema": [
                "type": "object", "properties": ["handoff_id": ["type": "string", "format": "uuid"]],
                "required": ["handoff_id"], "additionalProperties": false,
            ] as [String: Any],
        ] as [String: Any]]]
    }

    let id: String
    let owner: String
    let url: URL
    let key: Data
    let expires: Date
    let verified: Date
    let previous: Data?
    let rotateUntil: Date?

    enum Failure: Error, Equatable {
        case invalid, conflict, unavailable, callback(String)
    }

    struct Post: Sendable {
        let url: URL
        let headers: [String: String]
        let body: Data
    }

    struct Response: Sendable {
        let status: Int
        var data = Data()
        var accepted: Bool { (200..<300).contains(status) }
        var transient: Bool { [408, 425, 429].contains(status) || (500..<600).contains(status) }
    }

    typealias Transport = @Sendable (Post) async throws -> Response

    /// The transport also resolves and pins a public address for every POST.
    static func callback(_ params: [String: Any], name: String = event) throws -> URL {
        guard params["name"] as? String == name,
              Set(params.keys).isSubset(of: ["name", "arguments", "delivery", "cursor", "ttlMs", "_meta"]),
              params["arguments"] == nil || (params["arguments"] as? [String: Any])?.isEmpty == true,
              params["cursor"] == nil || params["cursor"] is NSNull,
              let delivery = params["delivery"] as? [String: Any], delivery["mode"] as? String == "webhook",
              Set(delivery.keys).isSubset(of: ["mode", "url", "secret"]),
              let raw = delivery["url"] as? String, raw.utf8.count <= 4096,
              let parts = URLComponents(string: raw), parts.scheme == "https",
              parts.port == nil || parts.port == 443, parts.user == nil, parts.password == nil, parts.fragment == nil,
              let host = parts.host?.lowercased(), host.utf8.count <= 253,
              host.wholeMatch(of: /[a-z0-9.-]+/) != nil,
              ["chatgpt.com", "openai.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }),
              let url = parts.url, url.host()?.lowercased() == host
        else { throw Failure.invalid }
        return url
    }

    private static func secret(_ raw: String) throws -> Data {
        guard raw.hasPrefix("whsec_"), raw.utf8.count <= 96,
              let value = Data(base64Encoded: String(raw.dropFirst(6))), (24...64).contains(value.count)
        else { throw Failure.invalid }
        return value
    }

    // Parse the untyped JSON on the caller’s actor. Only a Sendable Post
    // crosses into the network transport, including in standalone check builds.
    nonisolated(nonsending) static func prepare(
        _ params: [String: Any], owner: String, saved: Self?, now: Date, post: Transport,
        name: String = event, scope: String = "{}"
    ) async throws -> Self {
        let url = try callback(params, name: name)
        if let saved, saved.expires > now, saved.url != url || saved.owner != owner { throw Failure.conflict }
        let prior = saved.flatMap { $0.owner == owner && $0.url == url && $0.expires > now ? $0 : nil }
        guard let delivery = params["delivery"] as? [String: Any],
              let raw = delivery["secret"] as? String else { throw Failure.invalid }
        let key = try secret(raw)
        var lifetime: TimeInterval = 86_400
        if let ttl = params["ttlMs"], !(ttl is NSNull) {
            guard let amount = ttl as? NSNumber, CFGetTypeID(amount) != CFBooleanGetTypeID(),
                  amount.doubleValue > 0, amount.doubleValue.isFinite, amount.doubleValue.rounded() == amount.doubleValue
            else { throw Failure.invalid }
            lifetime = min(lifetime, amount.doubleValue / 1000)
        }
        let identity = [owner, url.absoluteString, name, scope].joined(separator: "\n")
        let digest = SHA256.hash(data: Data(identity.utf8))
        let legacy = "sub_" + digest.map { String(format: "%02x", $0) }.joined()
        // Keep existing grants and library event identifiers stable. Encode
        // the full digest more compactly for a new handoff subscription.
        let id: String
        if name == Self.event && prior?.id != legacy {
            let compact = Data(digest).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            id = "sub_" + compact
        } else {
            id = legacy
        }
        let rotating = prior.map { $0.key != key } ?? false
        let previousValid = (prior?.rotateUntil ?? .distantPast) > now
        let cached = prior.map { now.timeIntervalSince($0.verified) < 300 && now >= $0.verified } ?? false
        // Use whole seconds for ordinary grants without extending the TTL.
        // Keep precision when rounding could cost more than half a short grant.
        let end = now.addingTimeInterval(lifetime)
        let expires = lifetime >= 2 ? Date(timeIntervalSince1970: end.timeIntervalSince1970.rounded(.down)) : end
        let item = Self(id: id, owner: owner, url: url, key: key, expires: expires,
                        verified: cached ? prior?.verified ?? now : now,
                        previous: rotating ? prior?.key : (previousValid ? prior?.previous : nil),
                        rotateUntil: rotating ? now.addingTimeInterval(300) : (previousValid ? prior?.rotateUntil : nil))
        if !cached {
            let challenge = UUID().uuidString.lowercased()
            let data = try JSONSerialization.data(withJSONObject: ["type": "verification", "challenge": challenge])
            let request = item.signed("msg_" + UUID().uuidString, data, now: now)
            let response = try await post(request)
            try Task.checkCancellation()
            guard response.accepted,
                  let object = try? JSONSerialization.jsonObject(with: response.data) as? [String: Any],
                  let echo = object["challenge"] as? String, echo.utf8.count == challenge.utf8.count,
                  equal(Data(challenge.utf8), Data(echo.utf8)) else { throw Failure.callback("challenge_failed") }
        }
        return item
    }

    /// CryptoKit verifies the one-time echo in constant time.
    private static func equal(_ expected: Data, _ actual: Data) -> Bool {
        let key = SymmetricKey(size: .bits256)
        let tag = HMAC<SHA256>.authenticationCode(for: expected, using: key)
        return HMAC<SHA256>.isValidAuthenticationCode(tag, authenticating: actual, using: key)
    }

    var acknowledgement: [String: Any] {
        let seconds = expires.timeIntervalSince1970
        let precise = seconds != seconds.rounded()
        // The .iso8601(timeZone:…) factory omits the zone from the output.
        // ChatGPT needs an explicit UTC suffix to save a verified subscription.
        let refresh = expires.ISO8601Format(.init(includingFractionalSeconds: precise, timeZone: .gmt))
        return ["id": id, "refreshBefore": refresh, "cursor": NSNull(), "truncated": false]
    }

    func delivery(id: UUID, started: Date, now: Date) throws -> Post {
        try delivery(eventID: "evt_" + id.uuidString, name: Self.event,
                     payload: ["handoff_id": id.uuidString], started: started, now: now)
    }

    func delivery(eventID: String, name: String, payload: [String: String], started: Date, now: Date) throws -> Post {
        let data = try JSONSerialization.data(withJSONObject: [
            "eventId": eventID, "name": name, "timestamp": started.ISO8601Format(),
            "data": payload, "cursor": NSNull(),
        ], options: [.sortedKeys])
        return signed(eventID, data, now: now)
    }

    private func signed(_ eventID: String, _ body: Data, now: Date) -> Post {
        let timestamp = String(Int(now.timeIntervalSince1970))
        let message = Data("\(eventID).\(timestamp).".utf8) + body
        func signature(_ bytes: Data) -> String {
            let tag = HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: bytes))
            return "v1," + Data(tag).base64EncodedString()
        }
        var signatures = [signature(key)]
        if let previous, let rotateUntil, rotateUntil > now { signatures.append(signature(previous)) }
        return Post(url: url, headers: [
            "Content-Type": "application/json", "webhook-id": eventID,
            "webhook-timestamp": timestamp, "webhook-signature": signatures.joined(separator: " "),
            "X-MCP-Subscription-Id": id,
        ], body: body)
    }
}
