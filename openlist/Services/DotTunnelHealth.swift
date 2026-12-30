//
//  DotTunnelHealth.swift
//  openlist
//

import Foundation

/// Shared by the embedded runtime and the standalone development utility.
nonisolated enum DotTunnelHealth {
    private struct Unavailable: Error {}
    static func fetch(_ request: URLRequest) async throws -> Data {
        guard request.url?.host == "127.0.0.1", request.url?.scheme == "http" else { throw Unavailable() }
        let (body, response) = try await session.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Unavailable() }
        var data = Data()
        for try await byte in body {
            guard data.count < 256 * 1024 else { throw Unavailable() }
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

    static func makeSession(timeout: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForResource = timeout
        return URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
    }

    /// Only during startup. An open socket alone does not prove the key
    /// works. Wait for the first successful OpenAI poll and local readiness.
    static func ready(_ file: URL) async -> Bool {
        struct Health: Decodable {
            struct Details: Decodable { let last_success: String? }
            let status: String
            let state: String
            let details: Details?
        }
        guard let raw = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              let base = URL(string: raw), let port = base.port, (1025...65535).contains(port),
              raw == "http://127.0.0.1:\(port)" else { return false }
        do {
            let ready = try await fetch(URLRequest(url: base.appending(path: "readyz"), timeoutInterval: 3))
            guard String(decoding: ready, as: UTF8.self).hasPrefix("ready") else { return false }
            let json = try await fetch(URLRequest(url: base.appending(path: "health/control-plane"), timeoutInterval: 3))
            let health = try JSONDecoder().decode(Health.self, from: json)
            return health.status == "ok" && health.state == "polling" && health.details?.last_success != nil
        } catch { return false }
    }
}
