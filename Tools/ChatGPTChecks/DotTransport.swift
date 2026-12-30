#if canImport(OpenlistMCP)
import Foundation
import OpenlistMCP

/// End-to-end through the same loopback listener and stdio executable used
/// by a local client. The callback never leaves the test process.
extension ChatGPTChecks {
    static func dotTransport() async throws {
        let workspace = Workspace()
        defer { workspace.remove() }
        let connection = workspace.connect()
        let receiver = EventReceiver()
        let service = DotMCPService(connection: connection, port: 0) { try await receiver.post($0) }
        service.attach()
        require(!connection.dotAvailable && service.endpoint == nil, "Dot server should start off")
        service.setEnabled(true)
        await service.waitForTransition()
        guard let address = service.endpoint, let endpoint = URL(string: address),
              let token = connection.active?.dotToken, let helper = ProcessInfo.processInfo.environment["OPENLIST_MCP_HELPER"]
        else { fatalError("Private listener or helper unavailable") }
        let config = try service.configuration()
        require(config.contains(address) && config.contains(token) && config.contains("openlist-handoffs"), "Wrong dot configuration")
        // Exercise the exact account serialization used by the device-only
        // Keychain, without writing a real account or connecting to OpenAI.
        let runtime = ChatGPTAccounts.Account.Pickup(tunnelID: "tunnel_0123456789abcdef0123456789abcdef",
                                                     runtimeKey: "sk-runtime-fixture0000")
        var account = connection.active!
        account.dotPickup = runtime
        let encoded = try JSONEncoder().encode(account)
        var restored = try JSONDecoder().decode(ChatGPTAccounts.Account.self, from: encoded)
        require(restored.dotPickup?.runtimeKey == runtime.runtimeKey, "Saved pickup did not survive an account reload")
        restored.dotToken = "a different token"
        require(restored.dotPickup == nil, "Rotating the queue token kept access to the old tunnel")
        connection.updateWorkspaceAccount { $0.dotPickup = runtime }
        let exported = try service.configuration(format: .codex) + service.configuration(format: .json)
        require(!exported.contains(runtime.runtimeKey) && !exported.contains(runtime.tunnelID),
                "Queue configuration disclosed automatic pickup credentials")
        require(service.forgetSubscription() && connection.active?.dotPickup == nil &&
                connection.active?.dotToken == token && connection.dotAvailable, "Disconnect must preserve local pickup")
        let unusual = URL(fileURLWithPath: "/Applications/Team \u{22}Notes\u{22}.app")
        let name = try service.configuration(format: .name)
        let command = try service.configuration(bundle: unusual, format: .command)
        let urlKey = try service.configuration(format: .urlKey)
        let tokenKey = try service.configuration(format: .tokenKey)
        let url = try service.configuration(format: .url)
        let credential = try service.configuration(format: .token)
        require(name == "openlist-handoffs" && command == unusual.appendingPathComponent("Contents/MacOS/openlist-mcp").path
                && urlKey == "OPENLIST_MCP_URL" && tokenKey == "OPENLIST_MCP_TOKEN"
                && url == address && credential == token, "Guided setup must use exactly the private queue")
        let local = try service.configuration(bundle: unusual, format: .codex)
        require(local.contains("[mcp_servers.openlist-handoffs.env]") &&
                local.contains("command = \"/Applications/Team \\\"Notes\\\".app/Contents/MacOS/openlist-mcp\"") &&
                local.contains("OPENLIST_MCP_URL = \"\(address)\"") && local.contains("OPENLIST_MCP_TOKEN = \"\(token)\""),
                "Local client config did not quote the helper path or select the private endpoint")
        #if HANDOFF_TRANSPORT_CHECKS
        guard let port = endpoint.port.flatMap(UInt16.init(exactly:)),
              let queue = LocalQueue(config, testPort: port) else { fatalError("Setup rejected private queue") }
        try await queue.verify()
        @MainActor final class ActivityLog {
            var states: [LocalQueue.Activity] = []
            var ended = false
        }
        let log = ActivityLog()
        let watching = Task { @MainActor in
            try? await queue.watch { log.states.append($0) }
            log.ended = true
        }
        defer { watching.cancel() }
        for _ in 0..<100 where log.states.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        require(log.states == [.init(running: false, subscribed: false)], "Private queue stream missing its initial state")
        let otherConfig = config.replacingOccurrences(of: token, with: Data(repeating: 8, count: 32).base64EncodedString())
        guard let other = LocalQueue(otherConfig, testPort: port) else { fatalError("Wrong-token fixture malformed") }
        do {
            try await other.verify()
            fatalError("Setup accepted the wrong queue token")
        } catch ConnectionError.queue { }
        #endif
        let http = URLSession(configuration: .ephemeral)
        defer { http.invalidateAndCancel() }
        var invalid = URLRequest(url: endpoint)
        invalid.httpMethod = "POST"
        invalid.httpBody = Data(#"{"jsonrpc":"2.0","id":9,"method":"events/list"}"#.utf8)
        invalid.setValue("Bearer not-the-queue-token", forHTTPHeaderField: "Authorization")
        invalid.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        invalid.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (_, auth) = try await http.data(for: invalid)
        require((auth as? HTTPURLResponse)?.statusCode == 401, "Untrusted client could read the queue")
        require(service.lastCatalogRead == nil, "Copying, setup checks and bad credentials must not confirm a client")
        let request = work(.checklist, agent: .dot)
        require(connection.send(request), "Failed to make a pending assignment")
        let id = connection.handoffs[request.taskID]!.id.uuidString
        let messages: [[String: Any]] = [
            ["id": 1, "method": "initialize", "params": ["protocolVersion": "2025-11-25",
                "capabilities": [String: String](), "clientInfo": ["name": "handoff-check", "version": "1"]] as [String: Any]],
            ["method": "notifications/initialized"],
            ["id": 2, "method": "tools/list"],
            ["id": 3, "method": "events/list"],
            ["id": 4, "method": "events/subscribe", "params": subscription()],
            ["id": 5, "method": "tools/call", "params": ["name": "list_handoffs"]],
            ["id": 6, "method": "tools/call", "params": ["name": "claim_handoff", "arguments": ["handoff_id": id]] as [String: Any]],
            ["id": 7, "method": "tools/call", "params": ["name": "return_handoff", "arguments": [
                "handoff_id": id, "tasks": ["Check the itinerary", "Compare hotels"]] as [String: Any]] as [String: Any]],
            ["id": 8, "method": "events/unsubscribe", "params": subscription()],
            ["id": 9, "method": "tools/call", "params": ["name": "openlist_list_tasks"]],
        ]
        let replies = try await stdio(helper: helper, url: address, token: token, messages: messages)
        require(replies.count == 9, "Helper lost a request or answered a notification")
        require(service.lastCatalogRead != nil, "An initialized client must confirm setup without polling")
        let features = (replies[0]["result"] as? [String: Any])?["capabilities"] as? [String: Any]
        require(features?["events"] != nil && features?["tools"] != nil, "Missing event and tool capability")
        let tools = (replies[1]["result"] as? [String: Any])?["tools"] as? [[String: Any]]
        require(Set(tools?.compactMap { $0["name"] as? String } ?? []) == Set(DotInbox.Tool.allCases.map(\.rawValue)),
                "Extra library tool in dot catalog")
        let catalog = (replies[2]["result"] as? [String: Any])?["events"] as? [[String: Any]]
        require(catalog?.first?["name"] as? String == DotSubscription.event, "Missing event")
        let acknowledgement = replies[3]["result"] as? [String: Any]
        let deadline = acknowledgement?["refreshBefore"] as? String
        require(deadline?.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z/) != nil &&
                acknowledgement?["cursor"] is NSNull && acknowledgement?["truncated"] as? Bool == false,
                "Expected a whole-second UTC subscription acknowledgement over MCP")
        require(receiver.verified == 1 && replies[7]["result"] != nil && !connection.dotSubscribed,
                "Failed to verify or unsubscribe")
        #if HANDOFF_TRANSPORT_CHECKS
        for _ in 0..<100 where log.states.count < 5 { try await Task.sleep(for: .milliseconds(20)) }
        require(log.states == [
            .init(running: false, subscribed: false), .init(running: true, subscribed: false),
            .init(running: true, subscribed: true), .init(running: false, subscribed: true),
            .init(running: false, subscribed: false),
        ], "A task, subscription or result failed to update the live queue")
        #endif
        require(replies.last?["error"] != nil, "General library tool reached a private handoff")
        guard case .result(let review) = connection.handoffs[request.taskID]?.state,
              review.result.tasks == ["Check the itinerary", "Compare hotels"] else { fatalError("Draft missing through stdio") }
        let inbox = DotInbox(connection: connection)
        guard let original = connection.handoffs[request.taskID], inbox.update(original, with: "Include breakfast"),
              let change = connection.handoffs[request.taskID] else { fatalError("No revision") }
        let pickup = inbox.pickupRequest(change) ?? ""
        require(pickup.contains(change.id.uuidString) && !pickup.contains(token) && !pickup.contains(request.title) &&
                !pickup.contains("Include breakfast") && inbox.pickupRequest(original) == nil, "Pickup instructions shared private data")
        let key = change.id.uuidString
        let second: [[String: Any]] = [
            messages[0], messages[1],
            ["id": 2, "method": "tools/call", "params": ["name": "return_handoff", "arguments": [
                "handoff_id": id, "tasks": ["Too late"]] as [String: Any]] as [String: Any]],
            ["id": 3, "method": "tools/call", "params": ["name": "claim_handoff", "arguments": ["handoff_id": key]] as [String: Any]],
            ["id": 4, "method": "tools/call", "params": ["name": "return_handoff", "arguments": [
                "handoff_id": key, "tasks": ["Compare breakfast costs"]] as [String: Any]] as [String: Any]],
        ]
        let revised = try await stdio(helper: helper, url: address, token: token, messages: second)
        guard revised.count == 4, (revised[1]["result"] as? [String: Any])?["isError"] as? Bool == true,
              let result = revised[2]["result"] as? [String: Any],
              let fields = result["structuredContent"] as? [String: Any], fields["updates"] as? [String] == ["Include breakfast"],
              let prior = fields["previous_draft"] as? [String: Any], prior["tasks"] as? [String] == review.result.tasks,
              let latest = connection.handoffs[request.taskID], case .result(let changed) = latest.state,
              changed.result.tasks == ["Compare breakfast costs"] else { fatalError("Update through stdio failed") }
        #if HANDOFF_TRANSPORT_CHECKS
        // A rejected wake goes quiet. An explicit retry must open a new
        // pickup window, even though it preserves the occurrence ID.
        _ = try await stdio(helper: helper, url: address, token: token, messages: [messages[0], messages[1], messages[4]])
        let standby = LocalQueue.Activity(running: false, subscribed: true)
        let awake = LocalQueue.Activity(running: true, subscribed: true)
        try await eventually("Renewal left the tunnel open") { log.states.last == standby }
        let extra = work(.research, agent: .dot)
        receiver.respond = 413
        require(connection.send(extra), "Could not test a rejected wake")
        try await eventually("A rejected wake left the tunnel open") {
            connection.handoffs[extra.taskID]?.dot == .retry && log.states.suffix(2) == [awake, standby]
        }
        let rejected = connection.handoffs[extra.taskID]!
        let before = log.states.count
        receiver.respond = 204
        service.pickupDuration = .milliseconds(180)
        connection.notifyAgain(rejected)
        try await eventually("Manual retry did not reopen and pause the pickup window") {
            connection.handoffs[extra.taskID]?.dot == .notified && log.states.count >= before + 2
        }
        let posted = receiver.deliveries.count
        try await Task.sleep(for: .milliseconds(360))
        require(log.states.dropFirst(before) == [awake, standby] &&
                connection.handoffs[extra.taskID]?.id == rejected.id && receiver.deliveries.count == posted,
                "An unclaimed retry restarted or lost the assignment")
        #endif
        require(inbox.update(latest, with: "Return another draft"), "Couldn't request a second revision")
        connection.updateWorkspaceAccount { $0.dotPickup = runtime }
        service.setEnabled(false)
        guard case .result(let saved) = connection.handoffs[request.taskID]?.state,
              saved.result == changed.result else { fatalError("Disconnect discarded local review") }
        await service.waitForTransition()
        require(service.endpoint == nil && !connection.dotAvailable && connection.active?.dotToken == nil, "Disconnect didn't revoke")
        require(service.lastCatalogRead == nil, "Disconnect kept the previous client's status")
        require(connection.active?.dotPickup == nil && !service.pickup.configured, "Rotating the private queue must forget pickup")
        #if HANDOFF_TRANSPORT_CHECKS
        for _ in 0..<100 where !log.ended { try await Task.sleep(for: .milliseconds(20)) }
        require(log.ended, "Disconnect did not close the activity stream")
        #endif
        print("Passed isolated Dots loopback, stdio and subscription round trip")
    }

    private static func stdio(helper: String, url: String, token: String,
                              messages: [[String: Any]]) async throws -> [[String: Any]] {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: helper)
        process.environment = ["OPENLIST_MCP_URL": url, "OPENLIST_MCP_TOKEN": token]
        process.standardInput = input
        process.standardOutput = output
        let payload = try messages.reduce(into: Data()) { data, message in
            var fields = message
            fields["jsonrpc"] = "2.0"
            data.append(try JSONSerialization.data(withJSONObject: fields))
            data.append(10)
        }
        let deadline = Task {
            try await Task.sleep(for: .seconds(45))
            if process.isRunning { process.terminate() }
        }
        defer { deadline.cancel() }
        let status = try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Int32, any Error>) in
            process.terminationHandler = { waiter.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { waiter.resume(throwing: error); return }
            input.fileHandleForWriting.write(payload)
            input.fileHandleForWriting.closeFile()
        }
        require(status == 0, "Helper failed")
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return try data.split(separator: 10).map { try JSONSerialization.jsonObject(with: Data($0)) as! [String: Any] }
    }
}
#endif
