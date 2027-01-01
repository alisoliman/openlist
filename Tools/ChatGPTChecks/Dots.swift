import CryptoKit
import Foundation
import Network

extension ChatGPTChecks {
    static func dotQueue() async throws {
        let workspace = Workspace()
        defer { workspace.remove() }
        let connection = workspace.connect()
        let inbox = DotInbox(connection: connection)
        let request = work(.research, agent: .dot)
        require(!connection.send(request), "Accepted a dot without an endpoint")
        connection.dotAvailable = true
        connection.updateWorkspaceAccount { $0.dotToken = "synthetic" }
        let privateWork = work(.code)
        connection.handoffs[privateWork.taskID] = .init(request: privateWork)
        require(connection.send(request), "Could not queue explicit assignment")
        let job = connection.handoffs[request.taskID]!
        let id = job.id.uuidString
        let args = ["handoff_id": id]
        let listed = try inbox.call(.list, arguments: [:])
        let description = String(decoding: try JSONSerialization.data(withJSONObject: listed), as: UTF8.self)
        require(description.contains(id) && !description.contains(request.title) && !description.contains(request.taskID.uuidString)
                && !description.contains(privateWork.taskID.uuidString), "Queue exposed library or another agent's work")
        require((try? inbox.call(.claim, arguments: ["handoff_id": request.taskID.uuidString])) == nil, "Accepted a task UUID")
        require((try? inbox.call(.ask, arguments: args)) == nil, "Allowed a reply before claim")
        let claim = try inbox.call(.claim, arguments: args)
        let assignment = claim["assignment"] as! [String: String]
        let instructions = claim["instructions"] as? String ?? ""
        require(instructions.contains("ask_handoff") && instructions.contains("return_handoff") &&
                !instructions.contains("Return only JSON"), "Gave the dot instructions for a direct ChatGPT response")
        require(assignment == ["title": request.title, "instructions": request.instructions], "Claim included unrelated fields")
        require(try inbox.call(.claim, arguments: args)["already_claimed"] as? Bool == true, "Repeat claim wasn't idempotent")
        let questions: [[String: Any]] = [["kind": "guests", "label": "Who’s staying?", "required": true, "options": [String]()]]
        let followup: [String: Any] = ["handoff_id": id, "questions": questions]
        _ = try inbox.call(.ask, arguments: followup)
        _ = try inbox.call(.ask, arguments: followup)
        guard case .questions(let brief) = connection.handoffs[request.taskID]?.state else { fatalError("Missing adaptive reply") }
        require(brief.ask == request.instructions && !brief.canSend, "Overwrote the user's ask")
        brief.answers[0].choose(.pair)
        let reply = TaskHandoff(taskID: request.taskID, listID: request.listID, title: request.title,
                                note: nil, instructions: brief.instructions, action: .research, agent: .dot, model: "")
        require(connection.send(reply, replacing: job.id), "Could not send follow-up")
        let revision = connection.handoffs[request.taskID]!
        require(revision.id != job.id && (try? inbox.call(.claim, arguments: args)) == nil, "Previous claim still valid")
        let newID = revision.id.uuidString
        _ = try inbox.call(.claim, arguments: ["handoff_id": newID])
        let invalid: [String: Any] = ["handoff_id": newID, "text": "No sources"]
        require((try? inbox.call(.submit, arguments: invalid)) == nil, "Accepted uncited research")
        let result: [String: Any] = ["handoff_id": newID, "text": "Draft only.",
                                    "sources": [["title": "Sample", "url": "https://example.com/auckland"]]]
        _ = try inbox.call(.submit, arguments: result)
        _ = try inbox.call(.submit, arguments: result)
        require(connection.recent.isEmpty && connection.attentionCount == 1, "Reply bypassed review")
        guard case .result(let review) = connection.handoffs[request.taskID]?.state else { fatalError("Missing result") }
        require(review.result.sources.count == 1, "Source missing")
        let completed = connection.handoffs[request.taskID]!
        try dotBookmarks(request, sources: review.result.sources)
        let restore = connection.reviewRestoration(for: completed, outcome: "Added a note")
        connection.accepted(completed, outcome: "Added a note")
        require(connection.recent.count == 1 && (try? inbox.call(.submit, arguments: result)) == nil, "Replayed a closed result")
        restore(false)
        guard case .result(let reopened) = connection.handoffs[request.taskID]?.state else { fatalError("Undo lost a finished result") }
        require(connection.recent.isEmpty && reopened.result == review.result, "Undo lost the source or kept a stale receipt")
        let relaunched = workspace.connect()
        require(relaunched.recent.isEmpty && relaunched.handoffs[request.taskID]?.id == revision.id,
                "Undo left a stale receipt or lost the draft on restart")
        require((try? inbox.call(.claim, arguments: ["handoff_id": newID])) == nil, "Undo requeued a finished assignment")
        restore(true)
        require(connection.recent.map(\.id) == [revision.id] && connection.handoffs[request.taskID] == nil, "Redo didn't restore history")
        connection.clearRecent()
        require(connection.reviewBackups.allObjects.allSatisfy { $0.snapshot == nil }, "Clear left private drafts on the undo stack")
        restore(false)
        require(connection.handoffs[request.taskID] == nil, "Undo brought back cleared history")
        let changed = work(.checklist, agent: .dot)
        require(connection.send(changed), "Can't send another request")
        let other = connection.handoffs[changed.taskID]!
        connection.currentTask = { _ in false }
        let otherID = ["handoff_id": other.id.uuidString]
        require((try? inbox.call(.claim, arguments: otherID)) == nil, "Returned a stale snapshot")
        connection.discard(other)
        connection.currentTask = { _ in true }
        require((try? inbox.call(.claim, arguments: otherID)) == nil, "Returned a stopped request")

        // A later assignment takes precedence over recovering an old result.
        connection.handoffs[request.taskID] = completed
        let oldEdit = connection.reviewRestoration(for: completed, outcome: "Added a note")
        connection.accepted(completed, outcome: "Added a note")
        require(connection.send(request), "Couldn't reassign the task")
        let replacement = connection.handoffs[request.taskID]!
        oldEdit(false)
        require(connection.recent.isEmpty && connection.handoffs[request.taskID]?.id == replacement.id,
                "Undo reclaimed work from the new assignment")
        #if os(macOS)
        connection.updateWorkspaceAccount {
            $0.dotToken = "private-queue"
            $0.dotSite = siteFixture()
        }
        require(workspace.storage.value?.active?.dotSite != nil, "Missing saved pickup fixture")
        #endif
        connection.signOut()
        #if os(macOS)
        require(workspace.storage.value?.active?.dotSite == nil, "Sign-out retained the pickup key")
        #endif
        require(connection.reviewBackups.allObjects.allSatisfy { $0.snapshot == nil }, "Sign-out retained a private Undo snapshot")
        oldEdit(true)
        require(connection.recent.isEmpty && connection.handoffs.isEmpty, "Redo restored reviews after sign-out")
    }

    private static func dotBookmarks(_ request: TaskHandoff, sources: [HandoffDraft.Source]) throws {
        func table(_ titles: [String]) throws -> HandoffDraft {
            let rows = titles.enumerated().map { "\($0.element) | \($0.offset + 1) nights [1]" }
            return try HandoffDraft(text: (["Stay | Offer", "--- | ---"] + rows).joined(separator: "\n"),
                                    action: .research, sources: sources, searched: true)
        }
        let old = try table(["Kauri", "Bay", "Quay", "Quay", "Pier"])
        var edited = old
        edited.selection = [0, 1, 2, 4]
        let thread = DotConversation(previous: .init(request: request, brief: nil, updates: [], submitted: old,
                                                     edited: edited, excluded: [], asTasks: false, started: Date()))
        let new = try table(["Harbour", "Quay", "KAURI", "Bay", "Bay"])
        var revision = ChatGPTConnection.Handoff(request: request)
        revision.conversation = thread
        let review = revision.review(of: new)
        require(review.result.selection == [2] && new.selection.isEmpty && edited.selection == [0, 1, 2, 4],
                "Bookmark matched a missing or ambiguous option, or mutated another draft")
    }

    static func dotMessages() throws {
        let workspace = Workspace()
        defer { workspace.remove() }
        let connection = workspace.connect()
        connection.dotAvailable = true
        let inbox = DotInbox(connection: connection)
        let request = work(.checklist, agent: .dot)
        let task = request.taskID
        require(connection.send(request), "No dot request to steer")
        let initial = connection.handoffs[task]!
        let first = ["handoff_id": initial.id.uuidString]
        require(inbox.pickup(for: initial) == .prompt, "A manual pickup should be immediately available")
        connection.dotSubscribed = true
        require(inbox.pickup(for: initial) == nil && inbox.pickupRequest(initial) == nil, "Automatic pickup should not need copying")
        connection.dotSubscribed = false
        require(!inbox.update(initial, with: "  \n"), "Allowed an empty message")
        require(!inbox.update(initial, with: String(repeating: "é", count: 16_000)), "Updates bypassed the byte limit")
        require(inbox.update(initial, with: "  Include a buddy  "), "Couldn't change a queued request")
        let pending = connection.handoffs[task]!
        require(pending.id != initial.id && pending.dot == .queued, "Did not retire the first request")
        require((try? inbox.call(.claim, arguments: first)) == nil && !inbox.update(initial, with: "Again"),
                "A second window used the old assignment")
        let args = ["handoff_id": pending.id.uuidString]
        let claim = try inbox.call(.claim, arguments: args)
        require(claim["updates"] as? [String] == ["Include a buddy"] && claim["previous_draft"] == nil, "Lost pending update")
        let pickedUp = connection.handoffs[task]!
        require(inbox.pickup(for: pickedUp) == nil && inbox.pickup(for: initial) == nil, "A stale pickup was offered")
        require(inbox.pickup(for: pending) == nil && inbox.pickupRequest(pending) == nil,
                "A window still showing the queue could copy an already claimed assignment")
        require(inbox.update(pickedUp, with: "Allow 20 minutes"), "Couldn't steer work in progress")
        let stale: [String: Any] = ["handoff_id": pending.id.uuidString, "tasks": ["Stale reply"]]
        require((try? inbox.call(.submit, arguments: stale)) == nil, "Stale draft replaced the new message")
        let active = connection.handoffs[task]!
        let id = active.id.uuidString
        let ids = try inbox.call(.list, arguments: [:])["handoffs"] as! [[String: Any]]
        require(ids.count == 1 && ids[0].count == 2 && ids[0]["handoff_id"] as? String == id, "Queue listed updates or duplicate jobs")
        let next = try inbox.call(.claim, arguments: ["handoff_id": id])
        let sent = ["Include a buddy", "Allow 20 minutes"]
        require(next["updates"] as? [String] == sent, "Out-of-order messages")
        active.dotInput?.text = "Unsent private words"
        let questions: [[String: Any]] = [["kind": "choice", "label": "Where?", "required": true, "options": ["Video", "Office"]]]
        _ = try inbox.call(.ask, arguments: ["handoff_id": id, "questions": questions])
        guard case .questions(let question) = connection.handoffs[task]?.state else { fatalError("No question") }
        require(!inbox.update(active, with: "Interrupt"), "A stale message hid the question")
        question.answers[0].picks = ["Video"]
        let reply = TaskHandoff(taskID: task, listID: request.listID, title: request.title, note: nil,
                                instructions: question.instructions, action: .checklist, agent: .dot, model: "")
        require(connection.send(reply, replacing: active.id, brief: question), "Could not answer after an update")
        let answered = connection.handoffs[task]!
        require(answered.dotInput?.text == "Unsent private words", "A question swallowed pending input")
        let answeredID = answered.id.uuidString
        let claimed = try inbox.call(.claim, arguments: ["handoff_id": answeredID])
        require(claimed["updates"] as? [String] == sent && (claimed["assignment"] as? [String: String])?["instructions"] == question.instructions,
                "Question answer lost its updates")
        _ = try inbox.call(.submit, arguments: ["handoff_id": answeredID, "tasks": ["Call the buddy", "Set a timer"]])
        let returned = connection.handoffs[task]!
        guard case .result(let review) = returned.state else { fatalError("Review missing") }
        review.result.tasks[0] = "Private edit"
        review.excluded = [1]
        review.asTasks = true
        require(inbox.update(returned, with: "Add a break"), "Can't request a change")
        let restored = workspace.connect()
        restored.dotAvailable = true
        let other = DotInbox(connection: restored)
        let revision = restored.handoffs[task]!
        let reread = try other.call(.claim, arguments: ["handoff_id": revision.id.uuidString])
        require(reread["updates"] as? [String] == sent + ["Add a break"], "Relaunch lost messages")
        let json = String(decoding: try JSONSerialization.data(withJSONObject: reread), as: UTF8.self)
        require(json.contains("Call the buddy") && !json.contains("Private edit") && !json.contains("Unsent private words")
                && !json.contains(task.uuidString) && !json.contains(request.listID.uuidString), "Review edits, local IDs or unsent text escaped")
        require(other.restorePrevious(revision), "Previous draft wasn't recoverable")
        guard let recovered = restored.handoffs[task], case .result(let copy) = recovered.state else { fatalError("No prior result") }
        require(copy.result.tasks == ["Private edit", "Set a timer"] && copy.excluded == [1] && copy.asTasks &&
                recovered.conversation?.updates == sent && recovered.conversation?.previous == nil, "Local review edits lost")
        require(!other.restorePrevious(revision) && (try? other.call(.claim, arguments: ["handoff_id": revision.id.uuidString])) == nil,
                "Restoring review reopened a claim")
        restored.currentTask = { _ in false }
        require(!other.update(recovered, with: "Wrong task"), "Sent an update for a changed task")
        restored.currentTask = { _ in true }
        restored.dotAvailable = false
        require(!other.update(recovered, with: "Offline"), "Sent an update while disconnected")
        restored.dotAvailable = true
        copy.result.tasks[1] = "Edited timer"
        require(other.update(recovered, with: "Add a break"), "Could not revise a recovered draft")
        let replacementID = restored.handoffs[task]!.id.uuidString
        let replacement = try other.call(.claim, arguments: ["handoff_id": replacementID])
        let original = replacement["previous_draft"] as? [String: Any]
        require(original?["tasks"] as? [String] == ["Call the buddy", "Set a timer"] && original?.count == 3,
                "The dot received local edits or selections")
        let steps = ["Set a TIMER", "Add a break", "Call the buddy"]
        _ = try other.call(.submit, arguments: ["handoff_id": replacementID, "tasks": steps])
        guard let changed = restored.handoffs[task], case .result(let revised) = changed.state else { fatalError("No revision") }
        require(revised.excluded == [0] && revised.asTasks && revised.result.tasks == ["Set a TIMER", "Add a break", "Private edit"]
                && changed.conversation?.submitted?.tasks == steps, "A revision lost choices or changed the dot's copy")
        require(other.restorePrevious(changed) && restored.send(request, replacing: restored.handoffs[task]!.id),
                "Could not start fresh")
        let fresh = try other.call(.claim, arguments: ["handoff_id": restored.handoffs[task]!.id.uuidString])
        require(fresh["updates"] == nil && fresh["previous_draft"] == nil, "Fresh request inherited earlier private work")
    }

    static let testTopic = "task.created"
    static func subscription(url: String = "https://chatgpt.com/mcp-events/fixture", byte: UInt8 = 65) -> [String: Any] {
        let secret = "whsec_" + Data(repeating: byte, count: 32).base64EncodedString()
        return ["name": testTopic, "arguments": [String: Any](), "cursor": NSNull(),
                "delivery": ["mode": "webhook", "url": url, "secret": secret]]
    }

    static func dotEvents() async throws {
        for url in ["https://localhost/", "https://127.0.0.1/", "http://chatgpt.com/", "https://chatgpt.com:8443/",
                    "https://evilchatgpt.com/", "https://chatgpt.com.example.org/", "https://test@chatgpt.com/", "https://chatgpt.com/#x"] {
            require((try? MCPWebhook.callback(subscription(url: url), name: testTopic)) == nil, "Accepted unsafe callback")
        }
        for raw in ["127.0.0.1", "10.1.1.1", "172.16.0.1", "192.168.3.2", "169.254.169.254", "0.0.0.0", "224.1.2.3",
                    "100.85.1.2", "198.18.1.1", "203.0.113.1"] {
            require(!MCPHTTPS.isPublic(IPv4Address(raw)!), "Invalid destination class")
        }
        require(MCPHTTPS.isPublic(IPv4Address("8.8.8.8")!), "Rejected public address")
        let chunked = Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nab\r\n1\r\nc\r\n0\r\n\r\n".utf8)
        require(MCPHTTPS.parse(chunked, closed: true)?.data == Data("abc".utf8), "Bad chunked challenge")
        let redirect = Data("HTTP/1.1 302 Found\r\nLocation: https://example.com\r\n\r\n".utf8)
        require(MCPHTTPS.parse(redirect, closed: true)?.accepted == false, "Accepted redirect")
        let weak = ["name": testTopic, "delivery": ["mode": "webhook", "url": "https://chatgpt.com", "secret": "whsec_AA=="]] as [String: Any]
        let receiver = EventReceiver()
        let transport: MCPWebhook.Transport = { try await receiver.post($0) }
        let now = Date()
        for bad in [weak, subscription().merging(["ttlMs": -1]) { _, new in new }] {
            let item = try? await MCPWebhook.prepare(bad, owner: "fixture", saved: nil, now: now, name: testTopic, post: transport)
            require(item == nil, "Accepted bad signing parameters")
        }
        // Include fractional clock time even when the requested TTL is a whole number.
        let start = Date(timeIntervalSince1970: 1_800_000_000.375)
        let clockReceiver = EventReceiver()
        for (milliseconds, wire) in [
            (125, "2027-01-15T08:00:00.500Z"),
            (2_000, "2027-01-15T08:00:02Z"),
            (60_375, "2027-01-15T08:01:00Z"),
            (86_400_000, "2027-01-16T08:00:00Z"),
            (172_800_000, "2027-01-16T08:00:00Z"),
        ] {
            var args = subscription()
            args["ttlMs"] = milliseconds
            let grant = try await MCPWebhook.prepare(args, owner: "fixture", saved: nil, now: start, name: testTopic) {
                try await clockReceiver.post($0)
            }
            let end = start.addingTimeInterval(min(Double(milliseconds) / 1000, 86_400))
            require(grant.expires > start && grant.expires <= end && end.timeIntervalSince(grant.expires) < 1 &&
                    grant.acknowledgement["refreshBefore"] as? String == wire, "Incorrect webhook lifetime or timestamp precision")
        }
        let wrongEcho = try? await MCPWebhook.prepare(subscription(), owner: "fixture", saved: nil, now: now, name: testTopic) { _ in
            .init(status: 200, data: Data(#"{"challenge":"wrong"}"#.utf8))
        }
        require(wrongEcho == nil, "Accepted an unverified endpoint")
        try await sitePickup()
    }

    static func siteFixture(_ origin: String = "https://pickup.owner.chatgpt.site") -> DotSite {
        DotSite(origin: origin, serviceToken: String(repeating: "q", count: 43),
                deviceKey: Data(repeating: 9, count: 32).base64EncodedString(), ready: true)
    }

    static func sitePickup() async throws {
        for origin in ["https://chatgpt.site", "https://x.chatgpt.site.evil.org", "http://x.chatgpt.site",
                       "https://x.chatgpt.site/redirect", "https://test@x.chatgpt.site", "https://x.chatgpt.site:123",
                       "https://.chatgpt.site", "https://x.chatgpt.site?q=secret", "https://x.chatgpt.site#x",
                       "https://-bad.chatgpt.site", "https://127.0.0.1"] {
            require((try? siteFixture(origin).request()) == nil, "Site URL did not fail closed")
        }
        let workspace = Workspace()
        defer { workspace.remove() }
        let chat = workspace.connect(), receiver = PickupReceiver(), site = siteFixture()
        let events = DotEvents(connection: chat) { try await receiver.post($0) }
        events.delays = [.milliseconds(2), .milliseconds(2)]
        chat.onDotChange = { events.dispatch() }
        defer { events.stop(); chat.onDotChange = nil }
        chat.dotAvailable = true
        chat.updateWorkspaceAccount { $0.dotToken = "private" }
        let local = work(.checklist, agent: .dot)
        require(chat.send(local), "Manual handoff unavailable")
        let inbox = DotInbox(connection: chat)
        let old = chat.handoffs[local.taskID]!
        chat.updateWorkspaceAccount { $0.dotSite = site }
        events.dispatch()
        require(inbox.pickup(for: old) == .prompt, "Existing queue lost manual pickup")
        try await Task.sleep(for: .milliseconds(45))
        require(receiver.requests.isEmpty, "Idle or pre-pairing task triggered a request")
        let connected = try await events.check(site)
        require(connected && receiver.requests.count == 1, "Manual status check failed")
        let status = receiver.requests[0]
        require(status.url?.path == "/pickup/status" && status.httpBody == Data("{}".utf8), "Status included task data")
        let task = work(.checklist, agent: .dot)
        receiver.failures = [.retry]
        require(chat.send(task), "Could not delegate")
        let id = chat.handoffs[task.taskID]!.id
        try await eventually("Failed to wake dot") { chat.handoffs[task.taskID]?.dot == .notified }
        require(receiver.requests.count == 3, "Wake did not retry once")
        for request in receiver.requests.dropFirst() {
            let payload = try JSONDecoder().decode([String:String].self, from: request.httpBody!)
            require(request.url?.absoluteString == site.origin + "/pickup/wake" && request.httpMethod == "POST"
                && request.value(forHTTPHeaderField: "OAI-Sites-Authorization") == "Bearer " + site.serviceToken
                && request.value(forHTTPHeaderField: "X-Openlist-Device") == site.deviceKey
                && request.value(forHTTPHeaderField: "Authorization") == nil && !request.httpShouldHandleCookies
                && payload == ["handoff_id": id.uuidString.lowercased()], "Wake exposed task or account data")
        }
        let notified = chat.handoffs[task.taskID]!
        require(inbox.pickup(for: notified) == .details, "Delivery is not a claim")
        events.dispatch()
        try await Task.sleep(for: .milliseconds(50))
        require(receiver.requests.count == 3, "An unclaimed handoff kept polling")
        var attention = [UUID](), withdrawn = [UUID]()
        chat.onAttention = { attention.append($0.id) }
        chat.onWithdraw = { withdrawn.append($0) }
        receiver.failures = [.retry, .retry, .retry]
        require(inbox.update(notified, with: "Add a dessert"), "Could not steer")
        try await eventually("No retry offered") { chat.handoffs[task.taskID]?.dot == .retry }
        let failed = chat.handoffs[task.taskID]!
        require(failed.id != id && receiver.requests.count == 6, "Retries unbounded or reused old assignment")
        require(attention == [failed.id] && failed.needsAttention && chat.attentionCount == 1 &&
                chat.runningCount == 1 && inbox.pickup(for: failed) == .retry, "Missed wake stayed hidden or alerted repeatedly")
        let disk = try HandoffJournal.Job(failed).restored()
        require(disk.pickupID == site.id, "Journal lost the destination")
        chat.notifyAgain(failed)
        try await eventually("Could not resend") { chat.handoffs[task.taskID]?.dot == .notified }
        require(withdrawn.last == failed.id && chat.attentionCount == 0 &&
                inbox.pickup(for: failed) == .details, "A successful retry left a stale alert")
        let sent = receiver.requests.count
        let fields = ["handoff_id": failed.id.uuidString]
        _ = try inbox.call(.claim, arguments: fields)
        require(chat.handoffs[task.taskID]?.dot == .claimed, "Local claim missing")
        _ = try inbox.call(.submit, arguments: ["handoff_id": failed.id.uuidString, "tasks": ["Serve cake"]])
        guard case .result = chat.handoffs[task.taskID]?.state else { fatalError("Draft missing") }
        require(receiver.requests.count == sent, "A result went back through Sites")
        receiver.failures = [.unavailable]
        let lost = work(.enrich, agent: .dot)
        require(chat.send(lost), "Could not send expiry check")
        try await eventually("Revoked subscription treated as ready") { !chat.dotSubscribed }
        require(chat.active?.dotSite?.ready == false && chat.handoffs[lost.taskID]?.dot == .retry,
                "Revocation discarded assignment or left automatic delivery enabled")
        let before = receiver.requests.count
        chat.updateWorkspaceAccount { $0.dotSite = siteFixture() }
        events.dispatch()
        try await Task.sleep(for: .milliseconds(30))
        let stranded = chat.handoffs[lost.taskID]!
        chat.notifyAgain(stranded)
        require(receiver.requests.count == before && chat.handoffs[lost.taskID]?.dot == .retry &&
                inbox.pickup(for: stranded) == .prompt, "Pairing another Site replayed or stranded a pending task")
        _ = try inbox.call(.claim, arguments: ["handoff_id": stranded.id.uuidString])
        require(withdrawn.last == stranded.id && chat.handoffs[lost.taskID]?.needsAttention == false,
                "A local pickup after a failed wake left the task waiting on me")
        let canceled = work(.checklist, agent: .dot)
        require(chat.send(canceled), "Could not queue cancellation")
        chat.discard(chat.handoffs[canceled.taskID]!)
        try await Task.sleep(for: .milliseconds(30))
        require(receiver.requests.count == before, "Cancellation did not prevent a queued wake")
    }
}

@MainActor
final class PickupReceiver {
    var requests: [URLRequest] = []
    var failures: [DotSite.Failure] = []
    var subscribed = true
    func post(_ request: URLRequest) throws -> DotSite.Receipt {
        requests.append(request)
        if !failures.isEmpty { throw failures.removeFirst() }
        return .init(version: 1, subscribed: subscribed, sent: request.url?.path == "/pickup/wake",
                     refreshBefore: Date.now.addingTimeInterval(600).ISO8601Format(.init(includingFractionalSeconds: true)))
    }
}

@MainActor
final class EventReceiver {
    func post(_ item: MCPWebhook.Post) throws -> MCPWebhook.Response {
        let headers = item.headers
        let id = headers["webhook-id"]!, timestamp = headers["webhook-timestamp"]!
        let key = SymmetricKey(data: Data(repeating: 65, count: 32))
        let tag = HMAC<SHA256>.authenticationCode(for: Data("\(id).\(timestamp).".utf8) + item.body, using: key)
        ChatGPTChecks.require(headers["webhook-signature"] == "v1," + Data(tag).base64EncodedString(), "Invalid signature")
        ChatGPTChecks.require(id.hasPrefix("msg_"), "Expected a verification challenge")
        let body = try JSONDecoder().decode([String: String].self, from: item.body)
        return .init(status: 200, data: try JSONEncoder().encode(["challenge": body["challenge"]!]))
    }
}
