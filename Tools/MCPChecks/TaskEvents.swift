import CryptoKit
import Foundation
import MCP
import OpenlistMCP
import SwiftData

/// Real loopback JSON-RPC and a fake outbound callback. Tests never contact a provider.
@MainActor
private final class TaskReceiver {
    let key = Data(repeating: 47, count: 32)
    var verifications = 0
    var replies: [Int] = []
    var deliveries: [DotSubscription.Post] = []
    var rejectsChallenge = false
    var delayed = false

    func receive(_ post: DotSubscription.Post) async throws -> DotSubscription.Response {
        let h = post.headers
        let signed = Data("\(h["webhook-id"]!).\(h["webhook-timestamp"]!).".utf8) + post.body
        let tag = HMAC<SHA256>.authenticationCode(for: signed, using: SymmetricKey(data: key))
        check(h["webhook-signature"] == "v1," + Data(tag).base64EncodedString(), "valid task event signature")
        let body = try JSONSerialization.jsonObject(with: post.body) as! [String: Any]
        if let challenge = body["challenge"] as? String {
            verifications += 1
            if delayed { try await Task.sleep(for: .milliseconds(400)) }
            return .init(status: 200, data: try JSONEncoder().encode(["challenge": rejectsChallenge ? "no" : challenge]))
        }
        check(h["webhook-id"] == body["eventId"] as? String && h["X-MCP-Subscription-Id"]?.hasPrefix("sub_") == true,
              "webhook and occurrence IDs agree")
        deliveries.append(post)
        return .init(status: replies.isEmpty ? 204 : replies.removeFirst())
    }

    func expect(_ count: Int, _ topic: String, _ id: UUID) async throws {
        for _ in 0..<100 where deliveries.count < count { try await Task.sleep(for: .milliseconds(50)) }
        check(deliveries.count == count, "expected \(count) deliveries through \(topic), got \(deliveries.count)")
        let body = try JSONSerialization.jsonObject(with: deliveries[count - 1].body) as! [String: Any]
        check(body["name"] as? String == topic && body["data"] as? [String: String] == ["task_id": id.uuidString],
              "only the intended task ID in \(topic)")
    }
}

@MainActor
func checkTaskEvents(port: UInt16, schema: Schema) async throws {
    let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)])
    let suite = "openlist.mcp.events.check." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.mcpPort = Int(port)
    settings.mcpEnabled = true
    let token = FixtureTokenStore(token: try MCPKeychainTokenStore.generateToken())
    var rejectSave = false
    let store = Store(context: container.mainContext) { context in
        if rejectSave { throw CocoaError(.fileWriteUnknown) }
        try context.save()
    }
    store.context.autosaveEnabled = false
    store.bootstrap()
    let inbox = store.inboxList()!, project = TaskList(title: "Private project")
    store.context.insert(project)
    let document = DocumentContext(listID: project.id)
    var clock = Calendar.current.startOfDay(for: Date()).addingTimeInterval(43_200)
    let old = store.appendBlock(text: "Already overdue", to: document)
    old.dueDate = clock.addingTimeInterval(-120)
    old.includesTime = true
    try store.persistChanges()
    var previousObserver = 0
    store.onCommittedTaskActivity = { events in previousObserver += events.count }
    let receiver = TaskReceiver()
    let mcp = MCPIntegration(store: store, settings: settings, tokenStore: token, agentChangesURL: nil, eventDefaults: defaults,
                             post: { try await receiver.receive($0) }, now: { clock })
    mcp.start(storageAvailable: true)
    await mcp.waitForTransition()

    func rpc(_ method: String, _ params: [String: Any] = [:]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: mcp.url)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("2025-11-25", forHTTPHeaderField: "MCP-Protocol-Version")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 43, "method": method, "params": params])
        let (body, response) = try await URLSession.shared.data(for: request)
        check((response as? HTTPURLResponse)?.statusCode == 200, "MCP event HTTP status")
        return try JSONSerialization.jsonObject(with: body) as! [String: Any]
    }

    func advertised() async throws -> Bool {
        let reply = try await rpc("initialize", ["protocolVersion": "2025-11-25", "capabilities": [String: Any](),
                                                 "clientInfo": ["name": "events-check", "version": "1"]])
        let result = reply["result"] as! [String: Any]
        return (result["capabilities"] as! [String: Any])["events"] != nil
    }

    func arguments(_ name: String, url: String = "https://chatgpt.com/callback/private",
                   list: String? = nil, ttl: Int = 86_400_000) -> [String: Any] {
        ["name": name, "ttlMs": ttl, "arguments": ["list_id": list ?? project.id.uuidString],
         "delivery": ["mode": "webhook", "url": url, "secret": "whsec_" + receiver.key.base64EncodedString()]]
    }
    let initially = try await advertised()
    check(!initially && !mcp.taskEventsEnabled, "library events are opt-in")
    mcp.setTaskEventsEnabled(true)
    await mcp.waitForTransition()
    let enabled = try await advertised()
    check(enabled && !settings.mcpAllowsWrites, "event subscriptions do not require write permission")
    let list = try await rpc("events/list")["result"] as! [String: Any]
    let entries = list["events"] as! [[String: Any]]
    check(entries.compactMap { $0["name"] as? String }.sorted() == ["task.changed", "task.completed", "task.created", "task.overdue"],
          "library catalog is separate from Dots")
    var stream = URLRequest(url: URL(string: mcp.url)!, timeoutInterval: 5)
    stream.httpMethod = "POST"
    stream.setValue("Bearer \(token.token)", forHTTPHeaderField: "Authorization")
    stream.setValue("application/json", forHTTPHeaderField: "Content-Type")
    stream.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
    let params: [String: Any] = ["name": "task.created", "arguments": ["list_id": project.id.uuidString]]
    stream.httpBody = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": "live", "method": "events/stream", "params": params])
    let (bytes, response) = try await URLSession.shared.bytes(for: stream)
    check(response.mimeType == "text/event-stream" && mcp.subscriptionCount == 1, "local push subscription")
    var expected: UUID?
    for try await line in bytes.lines where line.hasPrefix("data:") {
        let envelope = try JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as! [String: Any]
        let received = envelope["params"] as! [String: Any]
        check((received["_meta"] as? [String: String])?["io.modelcontextprotocol/subscriptionId"] == "live", "subscription ID")
        if envelope["method"] as? String == "notifications/events/active" {
            _ = store.appendBlock(text: "Ignored", to: DocumentContext(listID: inbox.id))
            expected = store.appendBlock(text: "Filtered stream", to: document).id
            try store.persistChanges()
        } else {
            check(received["name"] as? String == "task.created" &&
                  received["data"] as? [String: String] == ["task_id": expected!.uuidString], "push delivers only IDs in the requested list")
            break
        }
    }
    bytes.task.cancel()
    for _ in 0..<60 where mcp.subscriptionCount != 0 { try await Task.sleep(for: .milliseconds(30)) }
    check(mcp.subscriptionCount == 0 && receiver.verifications == 0, "local streams require no callback and end on close")
    for bad in [arguments("handoff.requested"), arguments("task.created", list: "not a UUID"),
                arguments("task.completed", url: "http://127.0.0.1/callback"), arguments("task.created", url: "https://chatgpt.com.example.org/")] {
        let refused = try await rpc("events/subscribe", bad)
        check((refused["error"] as? [String: Any])?["code"] as? Int == -32602, "reject invalid topics, filters and hosts")
    }
    check(receiver.verifications == 0, "invalid callback never contacted")
    let created = arguments("task.created")
    receiver.rejectsChallenge = true
    let refused = try await rpc("events/subscribe", created)
    check((refused["error"] as? [String: Any])?["code"] as? Int == -32015 && mcp.subscriptionCount == 0, "challenge required")
    receiver.rejectsChallenge = false
    var subscriptions = Set<String>()
    for topic in ["task.created", "task.completed", "task.overdue", "task.created"] {
        let result = try await rpc("events/subscribe", arguments(topic))["result"] as! [String: Any]
        check(result["refreshBefore"] as? String == clock.addingTimeInterval(86_400).ISO8601Format(),
              "task webhooks return whole-second UTC expiration")
        subscriptions.insert(result["id"] as! String)
    }
    check(subscriptions.count == 3 && mcp.subscriptionCount == 3 && receiver.verifications == 4,
          "renewals reuse a subscription and distinct topics have distinct identities")
    let prefs = String(describing: defaults.persistentDomain(forName: suite))
    check(!prefs.contains("callback/private") && !prefs.contains(receiver.key.base64EncodedString()), "no plaintext subscription credentials in preferences")

    rejectSave = true
    let task = store.appendBlock(text: "Invented private task", to: document)
    do { try store.persistChanges(); fatalError("Save failure expected") } catch {}
    try await Task.sleep(for: .milliseconds(300))
    check(receiver.deliveries.isEmpty, "no historical events and no failed saves")
    rejectSave = false
    receiver.replies = [503, 204]
    try store.persistChanges()
    try await receiver.expect(2, "task.created", task.id)
    check(receiver.deliveries[0].body == receiver.deliveries[1].body && previousObserver > 0, "retry keeps the occurrence ID and existing capture observer")
    _ = store.appendBlock(text: "Another list", to: DocumentContext(listID: inbox.id))
    task.text = "Edited privately"
    try store.persistChanges()
    store.toggleCompletion(task)
    try store.persistChanges()
    try await receiver.expect(3, "task.completed", task.id)

    mcp.restart()
    await mcp.waitForTransition()
    check(mcp.subscriptionCount == 3 && receiver.verifications == 4, "restart restores subscriptions without any callbacks")
    _ = try await rpc("events/unsubscribe", created)
    let timed = store.appendBlock(text: "A timed task", to: document)
    timed.dueDate = clock.addingTimeInterval(5)
    timed.includesTime = true
    let day = store.appendBlock(text: "An all-day task", to: document)
    day.dueDate = clock
    let moved = store.appendBlock(text: "Rescheduled", to: document)
    moved.dueDate = timed.dueDate
    moved.includesTime = true
    try store.persistChanges()
    moved.dueDate = nil
    try store.persistChanges()
    clock = clock.addingTimeInterval(10)
    mcp.libraryChanged()
    try await receiver.expect(4, "task.overdue", timed.id)
    clock = Calendar.current.dateInterval(of: .day, for: clock)!.end.addingTimeInterval(1)
    mcp.libraryChanged()
    try await receiver.expect(5, "task.overdue", day.id)
    mcp.libraryChanged()
    try await Task.sleep(for: .milliseconds(600))
    check(receiver.deliveries.count == 5 && receiver.verifications == 4, "no duplicate deadlines or idle callbacks")

    receiver.replies = [410]
    store.toggleCompletion(day)
    try store.persistChanges()
    try await receiver.expect(6, "task.completed", day.id)
    check(mcp.subscriptionCount == 1, "410 retires just that subscription")
    mcp.restart(rotatingToken: true)
    await mcp.waitForTransition()
    check(mcp.subscriptionCount == 0, "resetting the token revokes previous subscriptions")
    _ = try await rpc("events/subscribe", arguments("task.completed", ttl: 150))
    clock = clock.addingTimeInterval(1)
    try await Task.sleep(for: .milliseconds(400))
    check(mcp.subscriptionCount == 0, "a subscription expires without renewal or polling")
    receiver.delayed = true
    let pending = Task { @MainActor in try await rpc("events/subscribe", created)["error"] != nil }
    for _ in 0..<60 where receiver.verifications < 6 { try await Task.sleep(for: .milliseconds(10)) }
    _ = try await rpc("events/unsubscribe", created)
    let rejected = try await pending.value
    check(rejected && mcp.subscriptionCount == 0, "a delayed verification cannot undo unsubscribe")
    receiver.delayed = false
    _ = try await rpc("events/subscribe", arguments("task.changed"))
    let baseline = receiver.deliveries.count
    let editing = store.appendBlock(text: "Check the meeting room", to: document)
    try store.persistChanges()
    try await receiver.expect(baseline + 1, "task.changed", editing.id)
    editing.text = "Check the spare meeting room"
    editing.dueDate = clock.addingTimeInterval(3600)
    try store.persistChanges()
    try await receiver.expect(baseline + 2, "task.changed", editing.id)
    editing.listID = inbox.id
    try store.persistChanges()
    try await receiver.expect(baseline + 3, "task.changed", editing.id)
    editing.text = "Outside the filter"
    try store.persistChanges()
    editing.listID = project.id
    try store.persistChanges()
    try await receiver.expect(baseline + 4, "task.changed", editing.id)
    check(store.trashBlocks([editing]), "remove the watched task")
    try await receiver.expect(baseline + 5, "task.changed", editing.id)
    try await Task.sleep(for: .milliseconds(300))
    check(receiver.deliveries.count == baseline + 5, "one change per commit, including moves in and out of the list")
    mcp.setTaskEventsEnabled(false)
    await mcp.waitForTransition()
    let after = try await advertised()
    check(!after && mcp.subscriptionCount == 0, "turning off events removes the capability and subscriptions")
    mcp.setTaskEventsEnabled(true)
    await mcp.waitForTransition()
    check(mcp.subscriptionCount == 0, "turning events on again never resurrects a subscription")
    mcp.setEnabled(false)
    await mcp.waitForTransition()
    check(!mcp.taskEventsEnabled, "disabling the server also disables event access")
}
