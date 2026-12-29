//
//  Tunnel.swift
//  Openlist Dot Setup
//

import CryptoKit
import Foundation
import Observation

/// An optional, separately launched Mac tool. No launch agent, shell, saved
/// profile or admin UI. The regular Openlist app never receives a Platform key.
@MainActor @Observable
final class Tunnel {
    enum Phase { case stopped, checking, connecting, listening, reconnecting }
    private(set) var phase: Phase = .stopped
    private(set) var notice: String?
    @ObservationIgnored private var managed: Task<Void, Never>?
    @ObservationIgnored private var client: Process?
    @ObservationIgnored private var scratch: URL?
    @ObservationIgnored private var generation = UUID()
    private(set) var queue: LocalQueue?
    private(set) var checkingQueue = false
    var running: Bool { phase != .stopped }

    @discardableResult
    func configure(_ text: String) async -> Bool {
        guard !running, !checkingQueue else { return false }
        queue = nil
        notice = nil
        guard let candidate = LocalQueue(text) else {
            notice = "Copy the configuration from OpenAI Dots in Openlist’s Agents settings."
            return false
        }
        let current = generation
        checkingQueue = true
        let available = (try? await candidate.verify()) != nil
        guard generation == current else { return false }
        checkingQueue = false
        guard available else { notice = ConnectionError.queue.errorDescription; return false }
        queue = candidate
        return true
    }

    static func valid(id: String, key: String) -> Bool {
        id.wholeMatch(of: /tunnel_[a-zA-Z0-9_-]{16,96}/) != nil
            && key.wholeMatch(of: /sk-[a-zA-Z0-9_-]{16,512}/) != nil && !key.lowercased().hasPrefix("sk-admin")
    }

    /// The official Homebrew 0.0.23 arm64 executable is ad-hoc signed.
    /// Pin its bytes before use and never follow a PATH or clipboard command.
    @concurrent private static func executable() async throws -> URL {
        let path = "/opt/homebrew/opt/tunnel-client/libexec/tunnel-client"
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard url.path == "/opt/homebrew/Cellar/tunnel-client/0.0.23/libexec/tunnel-client",
              let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
              SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined()
                == "3f155c955bc34a52bcb4bca567396d82838c69b68ecf6e89c4657008b6900eb7"
        else { throw ConnectionError.client }
        return url
    }

    func connect(id: String, key: String) {
        guard !running, let queue else { return }
        guard Self.valid(id: id, key: key) else { notice = ConnectionError.settings.errorDescription; return }
        let current = UUID()
        generation = current
        phase = .checking
        notice = nil
        managed = Task { [weak self] in
            guard let self else { return }
            do {
                guard (try? await queue.verify()) != nil else { throw ConnectionError.queue }
                let binary = try await Self.executable()
                try Task.checkCancellation()
                let root = FileManager.default.temporaryDirectory.appendingPathComponent("OpenlistDot-\(UUID())", isDirectory: true)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                scratch = root
                let file = root.appendingPathComponent("health.url")
                let doctor = try launch("doctor", binary, queue, id, key, file)
                let deadline = ContinuousClock.now.advanced(by: .seconds(30))
                while doctor.isRunning {
                    guard ContinuousClock.now < deadline else { throw ConnectionError.start }
                    try await Task.sleep(for: .milliseconds(150))
                }
                guard doctor.terminationStatus == 0 else { throw ConnectionError.start }
                try Task.checkCancellation()
                phase = .connecting
                let daemon = try launch("run", binary, queue, id, key, file)
                try await monitor(daemon, queue, file)
            } catch {
                guard generation == current else { return }
                stop()
                notice = (error as? ConnectionError ?? .start).errorDescription
            }
        }
    }

    func stop() {
        generation = UUID()
        managed?.cancel()
        checkingQueue = false
        managed = nil
        if let client, client.isRunning { client.terminate() }
        client = nil
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
        scratch = nil
        phase = .stopped
        notice = nil
    }

    func close() {
        stop()
        queue = nil
    }

    private func launch(_ command: String, _ binary: URL, _ local: LocalQueue, _ id: String,
                        _ key: String, _ file: URL) throws -> Process {
        try Task.checkCancellation()
        let root = file.deletingLastPathComponent()
        let child = Process()
        child.currentDirectoryURL = root
        child.executableURL = binary
        var arguments = [
            command, "--control-plane.tunnel-id", id, "--control-plane.api-key", "env:OPENLIST_RUNTIME_KEY",
            "--mcp.server-url", local.endpoint.absoluteString, "--mcp.oauth-discovery=disabled",
            "--mcp.extra-headers", "Authorization: env:OPENLIST_HANDOFF_AUTH",
            "--health.listen-addr", "127.0.0.1:0", "--health.url-file", file.path,
        ]
        #if DOT_SETUP_CHECKS
        guard let port = UInt16(ProcessInfo.processInfo.environment["OPENLIST_TEST_PORT"] ?? ""), port > 1024
        else { throw ConnectionError.start }
        arguments += ["--control-plane.base-url", "http://127.0.0.1:\(port)"]
        #endif
        child.arguments = arguments
        child.environment = ["PATH": "/usr/bin:/bin", "TMPDIR": root.path, "HOME": root.path,
                             "OPENLIST_RUNTIME_KEY": key, "OPENLIST_HANDOFF_AUTH": local.authorization]
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        client = child
        try child.run()
        return child
    }

    private func monitor(_ process: Process, _ queue: LocalQueue, _ file: URL) async throws {
        var lastGood = ContinuousClock.now
        var lastQueueCheck = lastGood
        var connected = false
        while process.isRunning {
            if ContinuousClock.now - lastQueueCheck > .seconds(10) {
                guard (try? await queue.verify()) != nil else { throw ConnectionError.queue }
                lastQueueCheck = .now
            }
            let ready = await Self.polling(file)
            try Task.checkCancellation()
            if ready {
                phase = .listening
                connected = true
                lastGood = .now
            } else {
                if connected { phase = .reconnecting }
                if ContinuousClock.now - lastGood > .seconds(90) {
                    throw connected ? ConnectionError.unavailable : ConnectionError.start
                }
            }
            try await Task.sleep(for: ready ? .seconds(5) : .seconds(1))
        }
        throw connected ? ConnectionError.unavailable : ConnectionError.start
    }

    /// An open port alone is insufficient. Verify the MCP readiness probe and
    /// a successful authenticated poll before suggesting plugin discovery.
    private static func polling(_ file: URL) async -> Bool {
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
            let ready = try await LocalQueue.fetch(URLRequest(url: base.appending(path: "readyz"), timeoutInterval: 3))
            guard String(decoding: ready, as: UTF8.self).hasPrefix("ready") else { return false }
            let json = try await LocalQueue.fetch(URLRequest(url: base.appending(path: "health/control-plane"), timeoutInterval: 3))
            let health = try JSONDecoder().decode(Health.self, from: json)
            return health.status == "ok" && health.state == "polling" && health.details?.last_success != nil
        } catch { return false }
    }
}
