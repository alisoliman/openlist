//
//  DotPickupTunnel.swift
//  openlist
//

#if canImport(OpenlistMCP) || DOT_RUNTIME_CHECKS
import Foundation
import Observation
import Security

/// Only the app's private queue can start the signed runtime. This is a
/// session in the app, never a service or login item. Closing its pipe also
/// ends the runtime if the parent disappears without running cleanup.
@MainActor @Observable
final class DotPickupTunnel {
    enum Phase: Equatable { case off, opening, connected, standby, failed }
    private(set) var phase: Phase = .off
    private(set) var notice: String?
    private(set) var setupEnds: Date?
    private(set) var tunnelID: String?
    var configured: Bool { tunnelID != nil }
    var connectingNewKey: Bool { phase == .opening && verified != nil }

    private struct Session {
        let id: String
        let key: String
        let endpoint: String
        let token: String
    }
    @ObservationIgnored private var session: Session?
    @ObservationIgnored private var verified: (() -> Bool)?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var subscribed = false
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var setup: Task<Void, Never>?
    @ObservationIgnored private var grace: Task<Void, Never>?
    @ObservationIgnored private var lifetime: FileHandle?
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var directory: URL?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored var setupDuration: TimeInterval = 300

    static func valid(id: String, key: String) -> Bool {
        id.wholeMatch(of: /tunnel_(?:[a-z0-9]{4}_)?[a-z0-9]{32}/) != nil
            && key.wholeMatch(of: /sk-[a-zA-Z0-9_-]{16,512}/) != nil && !key.lowercased().hasPrefix("sk-admin")
    }

    /// Restoring an existing connection must not contact OpenAI. A person
    /// choosing Connect provides a callback to save after the first good poll.
    func configure(id: String, key: String, token: String, endpoint: String, verified: (() -> Bool)? = nil) {
        close()
        #if DOT_RUNTIME_CHECKS
        let port = Int(ProcessInfo.processInfo.environment["OPENLIST_TEST_PORT"] ?? "") ?? 0
        #elseif OPENLIST_DEV
        let port = 45876
        #else
        let port = 45875
        #endif
        guard Self.valid(id: id, key: key), port > 1024, endpoint == "http://127.0.0.1:\(port)/mcp",
              let decoded = Data(base64Encoded: token), decoded.count == 32, decoded.base64EncodedString() == token
        else { return fail(.configuration) }
        self.verified = verified
        session = Session(id: id, key: key, endpoint: endpoint, token: token)
        tunnelID = id
        phase = .standby
        if verified != nil { openForSetup() }
    }

    /// The same commit and subscription events that wake external clients
    /// drive the embedded runtime directly. No local polling during standby.
    func update(running: Bool, subscribed: Bool) {
        guard session != nil else { return }
        let newlySubscribed = !self.subscribed && subscribed
        let changed = running != self.running || subscribed != self.subscribed
        self.running = running
        self.subscribed = subscribed
        guard changed else { return }
        if newlySubscribed && verified == nil { cancelSetup() }
        reconcile()
    }

    func openForSetup() {
        guard session != nil else { return }
        cancelSetup()
        setupEnds = .now.addingTimeInterval(setupDuration)
        setup = Task { [weak self, setupDuration] in
            try? await Task.sleep(for: .seconds(setupDuration))
            guard !Task.isCancelled, let self else { return }
            cancelSetup()
            reconcile()
        }
        reconcile()
    }

    /// A webhook can be consumed immediately. Let the first authenticated
    /// poll finish before asking a dot to call back through this tunnel.
    func readyForDelivery() async -> Bool {
        if phase == .opening { await worker?.value }
        return phase == .connected
    }

    func close() {
        cancelSetup()
        stopRuntime()
        session = nil
        tunnelID = nil
        verified = nil
        running = false
        subscribed = false
        notice = nil
        phase = .off
    }

    private func cancelSetup() {
        setup?.cancel()
        setup = nil
        setupEnds = nil
    }

    private func reconcile() {
        grace?.cancel()
        grace = nil
        if setup != nil || (running && subscribed) {
            if worker == nil, let session { start(session) }
        } else if worker != nil {
            // Let the last subscription or tool response reach the caller.
            grace = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled, let self else { return }
                stopRuntime()
                phase = .standby
            }
        }
    }

    private func stopRuntime() {
        generation = UUID()
        grace?.cancel()
        grace = nil
        worker?.cancel()
        worker = nil
        try? lifetime?.close()
        lifetime = nil
        process = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
    }

    private enum Failure: Error {
        case configuration, missing, connection, keychain, interrupted
        var message: String {
            switch self {
            case .configuration: "Check the tunnel ID and restricted key. Admin keys cannot be used."
            case .missing: "Openlist couldn’t verify its tunnel client. Install the signed Mac release."
            case .connection: "Couldn’t connect. Check your internet connection, tunnel ID and the key’s Tunnels Read and Use permissions."
            case .keychain: "Unlock this Mac’s Keychain and try again."
            case .interrupted: "The tunnel stopped. Reconnect to resume automatic pickup."
            }
        }
    }

    private func fail(_ error: Failure) {
        let unsaved = verified != nil
        cancelSetup()
        stopRuntime()
        if unsaved { session = nil; tunnelID = nil; verified = nil }
        notice = error.message
        phase = .failed
    }

    private func start(_ session: Session) {
        phase = .opening
        notice = nil
        let current = generation
        worker = Task { [weak self] in
            do {
                let helper = try await Self.executable()
                try Task.checkCancellation()
                guard let self, generation == current else { return }
                let file = try launch(session, helper: helper)
                let deadline = ContinuousClock.now.advanced(by: .seconds(35))
                while process?.isRunning == true && ContinuousClock.now < deadline {
                    if await DotTunnelHealth.ready(file) {
                        try Task.checkCancellation()
                        guard current == generation else { return }
                        if let verified {
                            guard verified() else { throw Failure.keychain }
                            self.verified = nil
                            if subscribed { cancelSetup() }
                        }
                        phase = .connected
                        reconcile()
                        return
                    }
                    try await Task.sleep(for: .milliseconds(500))
                }
                throw Failure.connection
            } catch {
                guard !Task.isCancelled, let self, generation == current else { return }
                fail(error as? Failure ?? .connection)
            }
        }
    }

    /// Use only the two embedded executables. Verify them before supplying
    /// secrets. Release builds also require Openlist's Developer ID team.
    @concurrent private static func executable() async throws -> URL {
        let folder = Bundle.main.bundleURL.appending(path: "Contents/Helpers")
        for name in ["openlist-dot", "tunnel-client-runtime"] {
            let url = folder.appending(path: name)
            guard url.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().appending(path: name).path,
                  FileManager.default.isExecutableFile(atPath: url.path) else { throw Failure.missing }
            var code: SecStaticCode?, requirement: SecRequirement?
            let flags = SecCSFlags(rawValue: 0)
            var rule = "identifier \"solimanali.openlist.\(name)\""
            #if !OPENLIST_DEV && !DOT_RUNTIME_CHECKS
            rule += " and anchor apple generic and certificate leaf[subject.OU] = \"Y5UE64R7TQ\""
            #endif
            guard SecStaticCodeCreateWithPath(url as CFURL, flags, &code) == errSecSuccess, let code,
                  SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess, let requirement,
                  SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
            else { throw Failure.missing }
        }
        return folder.appending(path: "openlist-dot")
    }

    private func launch(_ session: Session, helper: URL) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "Dot-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        directory = root
        let health = root.appending(path: "health.url")
        let child = Process(), pipe = Pipe()
        child.executableURL = helper
        child.currentDirectoryURL = root
        var arguments = [
            "run", "--control-plane.tunnel-id", session.id, "--control-plane.api-key", "env:OPENLIST_RUNTIME_KEY",
            "--control-plane.initial-poll-timeout", "2s", "--control-plane.exit-on-required-upgrade",
            "--mcp.server-url", session.endpoint, "--mcp.oauth-discovery=disabled",
            "--mcp.extra-headers", "Authorization: env:OPENLIST_HANDOFF_AUTH",
            "--health.listen-addr", "127.0.0.1:0", "--health.url-file", health.path,
        ]
        #if DOT_RUNTIME_CHECKS
        guard let port = UInt16(ProcessInfo.processInfo.environment["OPENLIST_TEST_PORT"] ?? ""), port > 1024
        else { throw Failure.configuration }
        arguments += ["--control-plane.base-url", "http://127.0.0.1:\(port)"]
        #endif
        child.arguments = arguments
        child.environment = ["PATH": "/usr/bin:/bin", "TMPDIR": root.path, "HOME": root.path,
                             "OPENLIST_RUNTIME_KEY": session.key, "OPENLIST_HANDOFF_AUTH": "Bearer " + session.token]
        child.standardInput = pipe
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        let current = generation
        child.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == current else { return }
                self.fail(self.phase == .opening ? .connection : .interrupted)
            }
        }
        try child.run()
        lifetime = pipe.fileHandleForWriting
        process = child
        return health
    }
}
#endif
