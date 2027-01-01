//
//  DotSite.swift
//  openlist
//

import Foundation
import Security

typealias DotSite = ChatGPTAccounts.Account.Pickup

/// The only two messages a Mac can send. The URL, device secret and Sites
/// credential travel together in Keychain. No user-supplied routes or redirects.
extension ChatGPTAccounts.Account.Pickup {
    nonisolated enum Failure: Error { case invalid, denied, unavailable, retry }
    nonisolated struct Receipt: Decodable, Sendable {
        let version: Int
        let subscribed: Bool
        let sent: Bool?
        let refreshBefore: String?

        func verified(at date: Date = .now) -> Bool {
            guard version == 1, subscribed, let refreshBefore else { return false }
            let instant = (try? Date(refreshBefore, strategy: .iso8601.time(includingFractionalSeconds: true)))
                ?? (try? Date(refreshBefore, strategy: .iso8601))
            return instant.map { $0 > date } == true
        }
    }
    typealias Post = @Sendable (URLRequest) async throws -> Receipt

    nonisolated var host: String? {
        guard origin.hasPrefix("https://"), origin.utf8.count <= 261 else { return nil }
        let domain = String(origin.dropFirst(8))
        guard domain.hasSuffix(".chatgpt.site"),
              domain.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
                  !$0.isEmpty && $0.utf8.count <= 63 && $0.first != "-" && $0.last != "-" &&
                      $0.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
              }) else { return nil }
        return domain
    }

    nonisolated func request(_ handoff: UUID? = nil) throws -> URLRequest {
        guard let host, let url = URL(string: origin + (handoff == nil ? "/pickup/status" : "/pickup/wake")),
              url.host() == host, (24...512).contains(serviceToken.utf8.count),
              serviceToken.utf8.allSatisfy({ (33...126).contains($0) }),
              Data(base64Encoded: deviceKey)?.count == 32 else { throw Failure.invalid }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + serviceToken, forHTTPHeaderField: "OAI-Sites-Authorization")
        request.setValue(deviceKey, forHTTPHeaderField: "X-Openlist-Device")
        let payload = handoff.map { ["handoff_id": $0.uuidString.lowercased()] } ?? [:]
        request.httpBody = try JSONEncoder().encode(payload)
        return request
    }

    nonisolated static func post(_ request: URLRequest) async throws -> Receipt {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == request.url else { throw Failure.denied }
        switch http.statusCode {
        case 200: break
        case 410: throw Failure.unavailable
        case 408, 429, 500...599: throw Failure.retry
        default: throw Failure.denied
        }
        guard http.mimeType == "application/json" else { throw Failure.denied }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 2048 else { throw Failure.invalid }
            data.append(byte)
        }
        return try JSONDecoder().decode(Receipt.self, from: data)
    }

    private nonisolated final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}

/// The signed app can accept a private setup offer from ChatGPT Desktop via
/// stdin. It only stages an offer. It never activates access or opens a library.
nonisolated struct DotInvitation: Codable, Equatable, Sendable {
    let origin: String
    let serviceToken: String
    let deviceKey: String
    let queueToken: String
    let created: Date
    // An existing Desktop credential may only continue its original queue.
    // A stale entry after Disconnect cannot silently regain access.
    var existingEntry: Bool = false
    var valid: Bool { (-3600...0).contains(created.timeIntervalSinceNow) }

    var site: DotSite { DotSite(origin: origin, serviceToken: serviceToken, deviceKey: deviceKey) }

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "openlist") + ".dot-setup",
         kSecAttrAccount as String: "pending",
         kSecAttrSynchronizable as String: false]
    }

    static func stage() -> Bool {
        struct Input: Decodable {
            let origin, serviceToken, deviceKey, queueToken: String
            let existingEntry: Bool
        }
        guard isatty(STDIN_FILENO) == 0, let input = readLine(), input.utf8.count < 2048,
              let fields = try? JSONDecoder().decode(Input.self, from: Data(input.utf8)),
              Data(base64Encoded: fields.queueToken)?.count == 32,
              Set([fields.serviceToken, fields.queueToken, fields.deviceKey]).count == 3 else { return false }
        let resuming = fields.existingEntry && pending().map {
            !$0.existingEntry && $0.queueToken == fields.queueToken && $0.origin == fields.origin
        } == true
        let offer = Self(origin: fields.origin, serviceToken: fields.serviceToken,
                         deviceKey: fields.deviceKey, queueToken: fields.queueToken, created: .now,
                         existingEntry: fields.existingEntry && !resuming)
        guard (try? offer.site.request()) != nil, let data = try? JSONEncoder().encode(offer) else { return false }
        let value = [kSecValueData as String: data]
        let result = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if result != errSecItemNotFound { return result == errSecSuccess }
        var item = query.merging(value) { _, new in new }
        item[kSecAttrLabel as String] = "Openlist · Pending dot setup"
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func pending() -> Self? {
        var request = query
        request[kSecReturnData as String] = true
        var output: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &output) == errSecSuccess,
              let data = output as? Data, let offer = try? JSONDecoder().decode(Self.self, from: data)
        else { return nil }
        guard offer.valid else { clear(); return nil }
        return offer
    }

    static func clear() {
        SecItemDelete(query as CFDictionary)
    }
}
