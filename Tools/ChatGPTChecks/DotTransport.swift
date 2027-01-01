#if canImport(OpenlistMCP)
import Foundation
import OpenlistMCP

/// End-to-end through the same loopback listener and stdio executable used
/// by a local client. The callback never leaves the test process.
extension ChatGPTChecks {
    static func dotTransport() async throws {
        try await devicePickup()
        let workspace = Workspace()
        defer { workspace.remove() }
        let connection = workspace.connect()
        let receiver = PickupReceiver()
        let service = DotMCPService(connection: connection, port: 0) { try await receiver.post($0) }
        service.attach()
        require(!connection.dotAvailable && service.endpoint == nil, "Dot server should start off")
        service.setEnabled(true)
        await service.waitForTransition()
        guard let address = service.endpoint, let endpoint = URL(string: address),
              let token = connection.active?.dotToken, let helper = ProcessInfo.processInfo.environment["OPENLIST_MCP_HELPER"]
        else { fatalError("Private listener or helper unavailable") }
        let config = try service.configuration()
        require(config.contains(address) && config.contains(token) && config.contains(DotInbox.serverName), "Wrong dot configuration")
        // Exercise the exact account serialization used by the device-only
        // Keychain, without writing a real account or connecting to OpenAI.
        let runtime = siteFixture()
        var account = connection.active!
        account.dotSite = runtime
        let encoded = try JSONEncoder().encode(account)
        var restored = try JSONDecoder().decode(ChatGPTAccounts.Account.self, from: encoded)
        require(restored.dotSite?.deviceKey == runtime.deviceKey, "Saved pickup did not survive an account reload")
        restored.dotToken = "a different token"
        require(restored.dotSite == nil, "Rotating the queue token kept access to the old Site")
        connection.updateWorkspaceAccount { $0.dotSite = runtime }
        let exported = try service.configuration(format: .codex) + service.configuration(format: .json)
        require(!exported.contains(runtime.deviceKey) && !exported.contains(runtime.serviceToken),
                "Queue configuration disclosed automatic pickup credentials")
        require(service.useLocalOnly() && connection.active?.dotSite == nil &&
                connection.active?.dotToken == token && connection.dotAvailable, "Disconnect must preserve local pickup")
        let unusual = URL(fileURLWithPath: "/Applications/Team \u{22}Notes\u{22}.app")
        let name = try service.configuration(format: .name)
        let command = try service.configuration(bundle: unusual, format: .command)
        let urlKey = try service.configuration(format: .urlKey)
        let tokenKey = try service.configuration(format: .tokenKey)
        let url = try service.configuration(format: .url)
        let credential = try service.configuration(format: .token)
        require(name == DotInbox.serverName && command == unusual.appendingPathComponent("Contents/MacOS/openlist-mcp").path
                && urlKey == "OPENLIST_MCP_URL" && tokenKey == "OPENLIST_MCP_TOKEN"
                && url == address && credential == token, "Guided setup must use exactly the private queue")
        let local = try service.configuration(bundle: unusual, format: .codex)
        require(local.contains("[mcp_servers.\(DotInbox.serverName).env]") &&
                local.contains("command = \"/Applications/Team \\\"Notes\\\".app/Contents/MacOS/openlist-mcp\"") &&
                local.contains("OPENLIST_MCP_URL = \"\(address)\"") && local.contains("OPENLIST_MCP_TOKEN = \"\(token)\""),
                "Local client config did not quote the helper path or select the private endpoint")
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
        require(features?["events"] == nil && features?["tools"] != nil, "Local queue must expose tools only")
        let tools = (replies[1]["result"] as? [String: Any])?["tools"] as? [[String: Any]]
        require(Set(tools?.compactMap { $0["name"] as? String } ?? []) == Set(DotInbox.Tool.allCases.map(\.rawValue)),
                "Extra library tool in dot catalog")
        require([2, 3, 7].allSatisfy { replies[$0]["error"] != nil } && receiver.requests.isEmpty,
                "Local queue accepted a remote subscription")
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
        require(inbox.update(latest, with: "Return another draft"), "Couldn't request a second revision")
        connection.updateWorkspaceAccount { $0.dotSite = runtime }
        service.setEnabled(false)
        guard case .result(let saved) = connection.handoffs[request.taskID]?.state,
              saved.result == changed.result else { fatalError("Disconnect discarded local review") }
        await service.waitForTransition()
        require(service.endpoint == nil && !connection.dotAvailable && connection.active?.dotToken == nil, "Disconnect didn't revoke")
        require(service.lastCatalogRead == nil, "Disconnect kept the previous client's status")
        require(connection.active?.dotSite == nil && service.site == nil, "Rotating the private queue must forget pickup")
        print("Passed isolated Dots loopback, stdio and Sites separation")
    }

    /// A new user with no grant can get a draft, relaunch and review it.
    /// Direct models and automatic title planning remain unavailable.
    private static func devicePickup() async throws {
        let space = Workspace()
        defer { space.remove() }
        let plan = space.storage.value!.active!
        space.storage.value = nil
        func open() -> ChatGPTConnection {
            let connection = ChatGPTConnection(defaults: UserDefaults(suiteName: space.suite)!,
                                                journal: space.journal, storage: space.storage)
            connection.currentTask = { _ in true }
            return connection
        }
        let chat = open(), fake = PickupReceiver(), sample = siteFixture()
        let offer = DotInvitation(origin: sample.origin, serviceToken: sample.serviceToken, deviceKey: sample.deviceKey,
                                  queueToken: HandoffJournal.makeKey().base64EncodedString(), created: .now)
        let service = DotMCPService(connection: chat, port: 0) { try await fake.post($0) }
        service.attach()
        require(!service.enabled && !chat.showsHandoffs && fake.requests.isEmpty && space.storage.value == nil,
                "An idle launch created a connection")
        let stale = DotInvitation(origin: sample.origin, serviceToken: sample.serviceToken, deviceKey: sample.deviceKey,
                                  queueToken: offer.queueToken, created: Date.now.addingTimeInterval(-3601))
        do {
            _ = try await service.pair(stale)
            fatalError("Allowed an expired invitation")
        } catch DotMCPService.PairError.changed {}
        require(fake.requests.isEmpty && space.storage.value == nil, "Expired setup must not contact a Site or open storage")
        let ready = try await service.pair(offer)
        require(ready && chat.dotAvailable && chat.dotSubscribed && chat.canDraft && chat.showsHandoffs &&
                !chat.offersTaskSignIn && chat.accounts.saved.isEmpty && chat.active == nil, "Device-only setup failed")
        require(!chat.enabled && !chat.connected && !chat.send(work(.enrich)) && !chat.setPlanningPreference(true),
                "Local connection enabled plan access")
        require(fake.requests.count == 1 && fake.requests.first?.url?.path == "/pickup/status", "Setup started work")
        let request = work(.checklist, agent: .dot)
        require(chat.send(request), "Can't send to a dot without plan sign-in")
        try await eventually("No wake for device-only request") { chat.handoffs[request.taskID]?.dot == .notified }
        let inbox = DotInbox(connection: chat), id = chat.handoffs[request.taskID]!.id.uuidString
        _ = try inbox.call(.claim, arguments: ["handoff_id": id])
        _ = try inbox.call(.submit, arguments: ["handoff_id": id, "tasks": ["Bring cups"]])
        let second = open()
        require(!second.enabled && !second.connected && second.draftAccount?.dotSite == service.site &&
                second.handoffs[request.taskID]?.id.uuidString == id, "Lost a local draft across launches")
        service.setEnabled(false)
        await service.waitForTransition()
        require(!chat.canDraft && !chat.dotSubscribed && chat.showsHandoffs && chat.draftAccount?.dotSite == nil &&
                chat.handoffs[request.taskID]?.id.uuidString == id, "Disconnect must preserve review and revoke access")
        require((try? inbox.call(.claim, arguments: ["handoff_id": id])) == nil, "Disconnected queue remained available")
        var reused = offer
        reused.existingEntry = true
        do {
            _ = try await service.pair(reused)
            fatalError("Reactivated a revoked local token")
        } catch DotMCPService.PairError.pending {}
        require(!chat.dotAvailable && fake.requests.count == 2, "Stale configuration made a request")
        await service.enableManualPickup()
        await service.waitForTransition()
        require(chat.canDraft && !chat.dotSubscribed && chat.draftAccount?.dotToken != offer.queueToken &&
                fake.requests.count == 2, "Manual pickup must not restore old access or send any request")
        chat.setEnabled(true)
        try chat.activate(plan)
        require(chat.connected && chat.accounts.device == nil && chat.active?.dotToken != nil &&
                open().handoffs[request.taskID]?.id.uuidString == id, "First plan sign-in lost the device-only draft")
        chat.signOut()
        await service.waitForTransition()
        require(!chat.dotAvailable && !chat.canDraft && open().draftAccount == nil, "Session returned after sign-out")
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
