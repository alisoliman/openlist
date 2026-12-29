//
//  DotHTTPS.swift
//  openlist
//

import Darwin
import Foundation
import Network
import Security

/// One bounded HTTP/1.1 exchange. Resolving a hostname and then giving the
/// hostname to a second resolver would leave a DNS rebinding window. Connect
/// only to the checked numeric address, and use the original name for TLS.
nonisolated final class DotHTTPS: @unchecked Sendable {
    typealias Response = DotSubscription.Response
    typealias Failure = DotSubscription.Failure
    private let queue = DispatchQueue(label: "openlist.handoff.delivery", qos: .utility)
    // All mutable state, including cancellation, is confined to queue.
    private var connection: NWConnection?
    private var completion: CheckedContinuation<Response, any Error>?
    private var received = Data()
    private var stopped = false

    static func send(_ post: DotSubscription.Post) async throws -> Response {
        let session = DotHTTPS()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                session.queue.async {
                    guard !session.stopped else { continuation.resume(throwing: CancellationError()); return }
                    session.completion = continuation
                    session.start(post)
                }
            }
        } onCancel: {
            session.queue.async { session.finish(.failure(CancellationError())) }
        }
    }

    private func start(_ post: DotSubscription.Post) {
        guard post.url.scheme == "https", let host = post.url.host(), !host.isEmpty,
              let parts = URLComponents(url: post.url, resolvingAgainstBaseURL: false) else {
            finish(.failure(Failure.callback("invalid_url")))
            return
        }
        queue.asyncAfter(deadline: .now() + 10) { [weak self] in self?.finish(.failure(Failure.callback("timeout"))) }
        let path = (parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath)
            + (parts.percentEncodedQuery.map { "?" + $0 } ?? "")
        var lines = ["POST \(path) HTTP/1.1", "Host: \(host)", "Connection: close",
                     "Accept: application/json", "Content-Length: \(post.body.count)"]
        for (key, value) in post.headers { lines.append("\(key): \(value)") }
        guard !lines.contains(where: { $0.contains("\r") || $0.contains("\n") }) else {
            finish(.failure(Failure.callback("invalid_url")))
            return
        }
        let request = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + post.body
        DispatchQueue.global(qos: .utility).async { [self] in
            let address = Self.resolve(host)
            queue.async { [self] in
                guard !stopped else { return }
                guard let address else { finish(.failure(Failure.callback("unreachable"))); return }
                connect(address, host: host, request: request)
            }
        }
    }

    static func isPublic(_ ip: IPv4Address) -> Bool {
        let bytes = Array(ip.rawValue)
        guard bytes.count == 4 else { return false }
        let a = bytes[0], b = bytes[1], c = bytes[2]
        guard a > 0, a < 224, a != 10, a != 127,
              !(a == 100 && (64...127).contains(b)),
              !(a == 169 && b == 254), !(a == 172 && (16...31).contains(b)),
              !(a == 192 && (b == 168 || (b == 0 && (c == 0 || c == 2)) || (b == 88 && c == 99))),
              !(a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100))),
              !(a == 203 && b == 0 && c == 113) else { return false }
        return true
    }

    private static func resolve(_ host: String) -> IPv4Address? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        var root: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &root) == 0, let base = root else { return nil }
        defer { freeaddrinfo(base) }
        var cursor: UnsafeMutablePointer<addrinfo>? = base
        while let node = cursor {
            if let raw = node.pointee.ai_addr, node.pointee.ai_family == AF_INET {
                var ip = raw.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                if let address = IPv4Address(Data(bytes: &ip, count: 4)), isPublic(address) { return address }
            }
            cursor = node.pointee.ai_next
        }
        return nil
    }

    private func connect(_ ip: IPv4Address, host: String, request: Data) {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_tls_server_name(options, host)
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_verify_block(options, { _, wrapper, complete in
            let trust = sec_trust_copy_ref(wrapper).takeRetainedValue()
            let policy = SecPolicyCreateSSL(true, host as CFString)
            complete(SecTrustSetPolicies(trust, policy) == errSecSuccess && SecTrustEvaluateWithError(trust, nil))
        }, DispatchQueue.global(qos: .utility))
        let channel = NWConnection(host: .ipv4(ip), port: .https, using: NWParameters(tls: tls))
        connection = channel
        channel.stateUpdateHandler = { [weak self] state in
            guard let self, !stopped else { return }
            switch state {
            case .ready:
                connection?.send(content: request, completion: .contentProcessed { [weak self] error in
                    guard let self, !stopped else { return }
                    if error != nil { finish(.failure(Failure.callback("unreachable"))) }
                    else { read() }
                })
            case .failed, .cancelled: finish(.failure(Failure.callback("unreachable")))
            default: break
            }
        }
        channel.start(queue: queue)
    }

    private func read() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, done, error in
            guard let self, !stopped else { return }
            if let data { received.append(data) }
            guard received.count <= 65536 else { finish(.failure(Failure.callback("response_too_large"))); return }
            if let parsed = Self.parse(received, closed: done) { finish(.success(parsed)) }
            else if error != nil || done { finish(.failure(Failure.callback("invalid_response"))) }
            else { read() }
        }
    }

    /// The callback has no redirect handling, cookie jar, proxy or auth retry.
    static func parse(_ bytes: Data, closed: Bool) -> Response? {
        guard let separator = bytes.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let header = String(decoding: bytes[..<separator.lowerBound], as: UTF8.self)
        let lines = header.components(separatedBy: "\r\n")
        let start = lines[0].split(separator: " ")
        guard start.count >= 2, ["HTTP/1.1", "HTTP/1.0"].contains(start[0]), let status = Int(start[1]) else { return nil }
        guard (200...299).contains(status), status != 204 else { return Response(status: status) }
        let fields = lines.dropFirst().map { $0.lowercased().split(separator: ":", maxSplits: 1) }
        var body = bytes[separator.upperBound...]
        if fields.contains(where: { $0.first == "transfer-encoding" && $0.last?.contains("chunked") == true }) {
            var result = Data()
            while let size = body.range(of: Data("\r\n".utf8)) {
                let hex = String(decoding: body[..<size.lowerBound], as: UTF8.self).split(separator: ";").first
                guard let hex, let count = Int(hex, radix: 16), (0...65536).contains(count) else { return nil }
                body = body[size.upperBound...]
                if count == 0 { return Response(status: status, data: result) }
                guard body.count >= count + 2, body.dropFirst(count).prefix(2) == Data("\r\n".utf8) else { return nil }
                result.append(body.prefix(count))
                body = body.dropFirst(count + 2)
            }
            return nil
        }
        if let length = fields.first(where: { $0.first == "content-length" })?.last {
            guard let n = Int(length.trimmingCharacters(in: .whitespaces)), n == body.count else { return nil }
        } else if !closed { return nil }
        return Response(status: status, data: Data(body))
    }

    private func finish(_ result: Result<Response, any Error>) {
        guard !stopped else { return }
        stopped = true
        connection?.cancel()
        connection = nil
        completion?.resume(with: result)
        completion = nil
    }
}
