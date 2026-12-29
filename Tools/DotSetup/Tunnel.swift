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
    enum Phase { case stopped, checking, connecting, listening, standby }
    private(set) var phase: Phase = .stopped
    private(set) var notice: String?
    @ObservationIgnored private var managed: Task<Void, Never>?
    @ObservationIgnored private var client: Process?
    @ObservationIgnored private var runner: Task<Void, Never>?
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var session: Session?
    private(set) var activity: LocalQueue.Activity?
    private struct Session {
        let queue: LocalQueue
        let id: String
        let key: String
        let file: URL
        let binary: URL
    }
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
                let settings = Session(queue: queue, id: id, key: key, file: file, binary: binary)
                session = settings
                try await checkConnection(settings)
                try await queue.watch { [weak self] activity in
                    guard let self, self.generation == current else { return }
                    self.update(activity)
                }
            } catch {
                guard generation == current else { return }
                stop()
                notice = (error as? ConnectionError ?? .queue).errorDescription
            }
        }
    }

    func stop() {
        generation = UUID()
        managed?.cancel()
        checkingQueue = false
        managed = nil
        stopClient()
        session = nil
        activity = nil
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
        scratch = nil
        phase = .stopped
        notice = nil
    }

    func close() {
        stop()
        queue = nil
    }

    /// Only a new setup window or a running handoff needs the OpenAI
    /// long-polling client. The local event response stays open during idle.
    private func update(_ next: LocalQueue.Activity) {
        guard activity != next else { return }
        let first = activity == nil
        activity = next
        pause?.cancel()
        if next.running {
            startClient()
        } else if first && !next.subscribed {
            openForSetup()
        } else if runner != nil {
            // Let the final tool or subscription response reach OpenAI.
            pauseAfter(.seconds(3))
        } else {
            phase = .standby
        }
    }

    func openForSetup() {
        guard session != nil, activity?.running != true else { return }
        startClient()
        pauseAfter(.seconds(300))
    }

    private func pauseAfter(_ duration: Duration) {
        pause?.cancel()
        pause = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let self, activity?.running == false else { return }
            stopClient()
            phase = .standby
        }
    }

    private func stopClient() {
        pause?.cancel()
        pause = nil
        runner?.cancel()
        runner = nil
        if let client, client.isRunning { client.terminate() }
        client = nil
    }

    /// Check the key on the user's explicit connect action, even if the
    /// queue is already subscribed and there is nothing to pick up.
    private func checkConnection(_ session: Session) async throws {
        let doctor = try launch("doctor", session)
        let limit = Task {
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled, doctor.process.isRunning { doctor.process.terminate() }
        }
        defer { limit.cancel() }
        var exit = doctor.exit.makeAsyncIterator()
        let status = await exit.next()
        try Task.checkCancellation()
        guard status == 0 else { throw ConnectionError.start }
    }

    private func startClient() {
        guard runner == nil, let session else { return }
        let current = generation
        phase = .connecting
        runner = Task { [weak self] in
            guard let self else { return }
            do {
                // Homebrew may have replaced the binary during standby.
                guard try await Self.executable() == session.binary else { throw ConnectionError.client }
                try Task.checkCancellation()
                try? FileManager.default.removeItem(at: session.file)
                let daemon = try launch("run", session)
                let deadline = ContinuousClock.now.advanced(by: .seconds(90))
                while daemon.process.isRunning && ContinuousClock.now < deadline {
                    if await Self.ready(session.file) {
                        try Task.checkCancellation()
                        phase = .listening
                        // Process termination and queue activity are the only
                        // things that can change this state. No health timer.
                        var exit = daemon.exit.makeAsyncIterator()
                        _ = await exit.next()
                        throw ConnectionError.unavailable
                    }
                    try await Task.sleep(for: .seconds(1))
                }
                throw ConnectionError.start
            } catch {
                guard !Task.isCancelled, generation == current else { return }
                stop()
                notice = (error as? ConnectionError ?? .start).errorDescription
            }
        }
    }

    private func launch(_ command: String, _ session: Session) throws -> (process: Process, exit: AsyncStream<Int32>) {
        let (binary, local, id, key, file) = (session.binary, session.queue, session.id, session.key, session.file)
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
        let (exit, continuation) = AsyncStream<Int32>.makeStream(bufferingPolicy: .bufferingNewest(1))
        child.terminationHandler = { process in
            continuation.yield(process.terminationStatus)
            continuation.finish()
        }
        client = child
        try child.run()
        return (child, exit)
    }

    /// An open port alone is insufficient. Verify the MCP readiness probe and
    /// a successful authenticated poll before suggesting plugin discovery.
    private static func ready(_ file: URL) async -> Bool {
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
