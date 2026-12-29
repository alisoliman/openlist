import Foundation
import MCP
import Observation
import OpenlistMCP

@Observable
final class MCPIntegration {
    enum Status: Equatable {
        case off, starting, running, failed(String)
    }

    enum ClientFormat: String, CaseIterable, Identifiable {
        case stdio, vscode
        var id: String { rawValue }
        var title: String {
            switch self {
            case .stdio: "Claude Desktop / stdio"
            case .vscode: "VS Code / HTTP"
            }
        }
    }

    private(set) var status = Status.off
    private let settings: AppSettings
    private let adapter: MCPStoreAdapter
    private let tokenStore: any MCPTokenStorage
    private let eventDefaults: UserDefaults
    private let eventsKey: String
    private let events: MCPTaskEvents
    private(set) var taskEventsEnabled: Bool
    private(set) var subscriptionCount = 0
    @ObservationIgnored private var attached = false
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var server: LocalMCPServer?
    @ObservationIgnored private var lifecycle: Task<Void, Never>?
    @ObservationIgnored private var tokenRotationPending = false
    private var generation = 0
    private var storageAvailable = false

    /// What agents changed, for Today's review; kept on this Mac only.
    let agentChanges: AgentChangeLog

    init(store: Store, settings: AppSettings, tokenStore: any MCPTokenStorage = MCPKeychainTokenStore(),
         agentChangesURL: URL? = AgentChangeLog.defaultURL, eventDefaults: UserDefaults = ReviewSession.defaults,
         post: @escaping DotSubscription.Transport = DotHTTPS.send, now: @escaping () -> Date = { .now }) {
        self.settings = settings
        self.agentChanges = AgentChangeLog(store: store, fileURL: agentChangesURL)
        self.adapter = MCPStoreAdapter(store: store, changeLog: agentChanges)
        self.tokenStore = tokenStore
        self.eventDefaults = eventDefaults
        events = MCPTaskEvents(store: store, defaults: eventDefaults, post: post, now: now)
        eventsKey = events.preference + ".enabled"
        taskEventsEnabled = settings.mcpEnabled && eventDefaults.bool(forKey: eventsKey)
        events.onCount = { [weak self] count in self?.subscriptionCount = count }
    }

    /// The running calendar the calendar tools read.
    var calendar: (any MCPCalendarAccess)? {
        get { adapter.calendar }
        set { adapter.calendar = newValue }
    }

    var url: String { "http://127.0.0.1:\(settings.mcpPort)/mcp" }
    var isRunning: Bool { status == .running }

    var statusText: String {
        switch status {
        case .off: "Off"
        case .starting: "Starting"
        case .running: settings.mcpAllowsWrites ? "Running - read and write" : "Running - read only"
        case .failed: "Unavailable"
        }
    }

    func start(storageAvailable: Bool) {
        self.storageAvailable = storageAvailable
        if !attached { events.attach(); attached = true }
        restart()
    }

    func setEnabled(_ enabled: Bool) {
        settings.mcpEnabled = enabled
        if !enabled {
            taskEventsEnabled = false
            eventDefaults.removeObject(forKey: eventsKey)
        }
        restart()
    }

    func setTaskEventsEnabled(_ enabled: Bool) {
        guard enabled != taskEventsEnabled, !enabled || settings.mcpEnabled else { return }
        taskEventsEnabled = enabled
        eventDefaults.set(enabled, forKey: eventsKey)
        restart()
    }

    func libraryChanged() { events.libraryChanged() }

    func setAllowsWrites(_ allowed: Bool) {
        settings.mcpAllowsWrites = allowed
        restart()
    }

    /// False, changing nothing, for a port outside 1024 to 65535, which the
    /// Port row says in its hint.
    func setPort(_ text: String) -> Bool {
        guard let port = Int(text), (1024...65535).contains(port) else { return false }
        settings.mcpPort = port
        restart()
        return true
    }

    func restart(rotatingToken: Bool = false) {
        tokenRotationPending = tokenRotationPending || rotatingToken
        events.stop(forget: tokenRotationPending || !settings.mcpEnabled || !taskEventsEnabled)
        generation &+= 1
        let current = generation
        let predecessor = lifecycle
        let oldServer = server
        predecessor?.cancel()
        server = nil
        token = nil
        status = settings.mcpEnabled ? .starting : .off
        lifecycle = Task { [weak self] in
            await predecessor?.value
            await oldServer?.stop()
            guard let self, generation == current else { return }
            guard settings.mcpEnabled else { return }
            guard storageAvailable else {
                status = .failed("AI agent access is unavailable because Openlist could not open its saved data. Temporary in-memory sessions are never exposed.")
                return
            }
            guard (1024...65535).contains(settings.mcpPort), let port = UInt16(exactly: settings.mcpPort) else {
                status = .failed("Choose a port from 1024 to 65535.")
                return
            }
            var candidate: LocalMCPServer?
            do {
                try Task.checkCancellation()
                let credential = try tokenRotationPending ? tokenStore.rotate() : tokenStore.loadOrCreate()
                tokenRotationPending = false
                var handler: LocalMCPServer.EventHandler?
                if taskEventsEnabled {
                    handler = { [weak self] method, fields in
                        guard let self else { return .unavailable }
                        return await self.event(method, fields: fields, generation: current)
                    }
                }
                let next = LocalMCPServer(
                    port: port, token: credential,
                    tools: OpenlistMCPTool.catalog(allowsWrites: settings.mcpAllowsWrites),
                    version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development",
                    events: handler
                ) { [weak self] name, arguments in
                    guard let self else { throw CancellationError() }
                    // The calling client, by the session it was given when it connected.
                    let client = MCPClient.name
                    return try await handle(name, arguments: arguments, client: client, generation: current)
                }
                candidate = next
                server = next
                _ = try await next.start()
                guard generation == current, settings.mcpEnabled, !Task.isCancelled else {
                    await next.stop()
                    return
                }
                token = credential
                status = .running
                if taskEventsEnabled { events.resume(token: credential) }
            } catch {
                await candidate?.stop()
                guard generation == current else { return }
                server = nil
                status = .failed("MCP could not start. \(error.localizedDescription) If this port is in use, choose another.")
            }
        }
    }

    private func event(_ method: String, fields: [String: MCPValue], generation current: Int) async -> MCPEventReply {
        func authorized() -> Bool {
            !Task.isCancelled && generation == current && isRunning && storageAvailable && settings.mcpEnabled && taskEventsEnabled
        }
        guard authorized() else { return .unavailable }
        do {
            let raw = try JSONEncoder().encode(fields)
            guard let params = try JSONSerialization.jsonObject(with: raw) as? [String: Any] else { return .invalidParams }
            if method == "events/stream" { return .stream(try events.listen(params)) }
            let result = try await events.handle(method, parameters: params)
            guard authorized() else { return .unavailable }
            return .success(try JSONDecoder().decode(MCPValue.self, from: JSONSerialization.data(withJSONObject: result)))
        } catch DotSubscription.Failure.invalid { return .invalidParams }
        catch DotSubscription.Failure.callback(let reason) { return .callbackFailed(reason: reason) }
        catch { return .unavailable }
    }

    /// Used by checks and by shutdown callers that must wait for the listener to close.
    func waitForTransition() async { await lifecycle?.value }

    func configuration(for format: ClientFormat, bundleURL: URL = Bundle.main.bundleURL) throws -> String {
        let token = try accessToken()
        #if OPENLIST_DEV
        let serverName = "openlist-dev"
        #else
        let serverName = "openlist"
        #endif
        let value: MCPValue
        switch format {
        case .stdio:
            value = .object(["mcpServers": .object([serverName: .object([
                "command": .string(bundleURL.appendingPathComponent("Contents/MacOS/openlist-mcp").path),
                "env": .object(["OPENLIST_MCP_URL": .string(url), "OPENLIST_MCP_TOKEN": .string(token)]),
            ])])])
        case .vscode:
            value = .object(["servers": .object([serverName: .object([
                "type": "http", "url": .string(url),
                "headers": .object(["Authorization": .string("Bearer \(token)")]),
            ])])])
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    func accessToken() throws -> String {
        guard isRunning, let token else {
            throw MCPCredentialError(message: "Enable MCP and wait for Running before copying connection details.")
        }
        return token
    }

    private func handle(_ name: String, arguments: [String: MCPValue], client: String?, generation: Int) throws -> MCPToolResult {
        try Task.checkCancellation()
        guard generation == self.generation, isRunning, settings.mcpEnabled, storageAvailable else {
            return MCPToolFailure(code: "access_revoked", message: "MCP access changed or was disabled. Reconnect using the current configuration.").result
        }
        return try adapter.call(name, arguments: arguments, allowsWrites: settings.mcpAllowsWrites, client: client)
    }
}
