//
//  HandoffCenter+T3.swift
//  openlist
//
//  Agents Openlist starts itself, through T3 Code: starting one, following
//  what it does, writing to it and stopping it.
//

import Foundation
import SwiftUI

enum T3State: Equatable {
    case off, connecting, on
    case failed(String)
}

/// An agent T3 Code has set up, and the models it offers, the first its choice.
nonisolated struct T3Provider: Equatable, Sendable {
    var id: String
    var kind: String
    var models: [Model]

    struct Model: Equatable, Sendable {
        var id: String
        /// Options with a "low" setting, for a quick look at a task.
        var efforts: [String]
    }

    var agent: HandoffAgent? {
        switch kind {
        case "claudeAgent": .claude
        case "codex": .codex
        default: nil
        }
    }
}

extension HandoffCenter {
    // MARK: Connecting

    /// Opens T3 Code's page, where the person approves Openlist.
    func connectT3() {
        guard isEnabled(.t3), t3State != .connecting else { return }
        t3State = .connecting
        Task {
            do {
                try await t3.connect(name: "Openlist") { [system] url in _ = system.open(url) }
                t3State = .on
                await refreshT3()
                NSApp.activate(ignoringOtherApps: true)
                resumeT3()
                lookSoon()
            } catch {
                t3State = .failed((error as? T3Failure)?.message ?? "T3 Code couldn’t connect Openlist. Try again.")
            }
        }
    }

    func disconnectT3() {
        stopFollowing()
        looking?.cancel()
        t3Providers = []
        t3State = .off
        Task { await t3.disconnect() }
    }

    /// Which agents T3 Code can start, and how far Openlist's approval goes.
    func refreshT3() async {
        guard isEnabled(.t3) else { return }
        guard t3.isConnected(at: system.now()) else {
            if t3.credential != nil { t3State = .failed(T3Failure.signedOut.message) }
            t3Providers = []
            return
        }
        do {
            let facts = try await t3.call("orchestrator_capabilities")
            t3Providers = (facts["providers"] as? [[String: Any]] ?? []).compactMap { provider in
                guard let id = provider["providerInstanceId"] as? String, let kind = provider["driverKind"] as? String,
                      (provider["constraints"] as? [Any] ?? []).isEmpty else { return nil }
                let models = (provider["models"] as? [[String: Any]] ?? []).compactMap { model -> T3Provider.Model? in
                    guard let id = model["id"] as? String else { return nil }
                    let efforts = (model["options"] as? [[String: Any]] ?? []).filter { ($0["values"] as? [Any] ?? []).contains { $0 as? String == "low" } }
                    return T3Provider.Model(id: id, efforts: efforts.compactMap { $0["id"] as? String })
                }
                return models.isEmpty ? nil : T3Provider(id: id, kind: kind, models: models)
            }
            t3State = .on
            observeT3()
        } catch let failure as T3Failure where failure == .closed {
            // It isn't open, which isn't a fault. What it had set up last still stands.
            t3State = .on
        } catch {
            t3State = .failed((error as? T3Failure)?.message ?? "T3 Code had a problem.")
        }
    }

    /// Whether Openlist can start the agent by itself, in the background.
    func canStart(_ agent: HandoffAgent) -> Bool {
        isEnabled(agent) && isEnabled(.t3) && providedByT3(agent)
    }

    func providedByT3(_ agent: HandoffAgent) -> Bool {
        guard t3.isConnected(at: system.now()), t3.credential?.canStart == true else { return false }
        return agent == .t3 || t3Providers.contains { $0.agent == agent }
    }

    // MARK: Starting

    /// Starts the agent on its task, in a copy of the project of its own.
    func launch(_ id: UUID) async {
        guard let handoff = live[id], handoff.background, handoff.thread == nil, mayGo(id, handoff), let task = store.block(id: id) else { return }
        do {
            guard let facts = handoff.choices.place?.facts() ?? (handoff.choices.place == nil ? HandoffPlace.Facts(path: "") : nil) else {
                return fail(id, "Can’t find \(handoff.folderName ?? "its folder")")
            }
            var arguments: [String: Any] = ["title": HandoffText.oneLine(task.text, 120), "runtimeMode": "auto",
                                            "outputSchema": HandoffResult.schema, "clientRequestId": "openlist-\(handoff.id.uuidString)"]
            var isRepository = facts.isRepository
            if facts.path.isEmpty {
                arguments["scratch"] = true
            } else {
                let project = try await project(facts)
                arguments["projectId"] = project.id
                isRepository = isRepository || project.isRepository
                var strategy: [String: Any] = ["type": isRepository ? "worktree" : "root"]
                if isRepository, let branch = facts.branch { (strategy["baseRef"], strategy["startFromOrigin"]) = (branch, false) }
                arguments["workspaceStrategy"] = strategy
            }
            if let selection = selection(for: handoff.agent) { arguments["modelSelection"] = selection }
            // It takes T3 Code a moment to get ready, in which a lot can happen to a task.
            guard mayGo(id, handoff) else { return }
            let files = try await upload(task)
            if !files.isEmpty { arguments["attachments"] = files }
            guard mayGo(id, handoff) else { return }
            let words = prompt(for: task, handoff).whole, given = given(task)
            arguments["message"] = words
            let started = try await t3.call("t3_thread_launch", arguments)
            guard let threadID = started["threadId"] as? String else { throw T3Failure(message: "T3 Code didn’t say which chat it started.") }
            let thread = Handoff.Thread(id: threadID, link: started["link"] as? String, runID: started["runId"] as? String)
            guard isWanted(id, handoff) else {
                // Not any more, so the agent stops again.
                var stopped = handoff
                stopped.thread = thread
                interrupt(stopped)
                if live[id]?.id == handoff.id { live[id]?.thread = thread }
                return standDown(id, handoff)
            }
            live[id]?.thread = thread
            live[id]?.prompt = words
            live[id]?.given = given
            save()
            follow(id)
        } catch let failure as T3Failure {
            guard live[id]?.id == handoff.id else { return }
            let need = switch failure.code {
            case "unreachable": "T3 Code isn’t running"
            case "signed_out": "Connect T3 Code again"
            case "project_missing": failure.message
            case "runtime_mode_escalation_denied", "capability_denied": "T3 Code won’t let Openlist start it"
            default: "T3 Code couldn’t start it"
            }
            fail(id, need, detail: failure.code == "project_missing" ? nil : failure.message)
        } catch {
            fail(id, "T3 Code couldn’t start it")
        }
    }

    /// T3 Code's project for the folder, made if it isn't there yet and the
    /// person's approval goes that far.
    func project(_ facts: HandoffPlace.Facts) async throws -> (id: String, isRepository: Bool) {
        let path = URL(fileURLWithPath: facts.path).resolvingSymlinksInPath().path
        func find() async throws -> (String, Bool)? {
            var cursor: Int? = 0
            while let page = cursor {
                let reply = try await t3.call("t3_project_list", ["cursor": page, "limit": 100])
                for project in reply["projects"] as? [[String: Any]] ?? [] {
                    guard let id = project["id"] as? String, let root = project["workspaceRoot"] as? String,
                          URL(fileURLWithPath: root).resolvingSymlinksInPath().path == path else { continue }
                    return (id, project["repositoryIdentity"] is [String: Any])
                }
                cursor = reply["nextCursor"] as? Int
            }
            return nil
        }
        if let known = try await find() { return known }
        let name = (facts.path as NSString).lastPathComponent
        do {
            let made = try await t3.call("t3_project_create", ["title": name, "workspaceRoot": facts.path, "createWorkspaceRootIfMissing": false])
            if let id = made["id"] as? String { return (id, made["repositoryIdentity"] is [String: Any]) }
        } catch let failure as T3Failure where failure.code == "invalid_request" {
            if let known = try await find() { return known }
        } catch let failure as T3Failure where ["capability_denied", "runtime_mode_escalation_denied"].contains(failure.code) {
            // Adding a project takes Full access, which Openlist doesn't ask for.
        }
        throw T3Failure(code: "project_missing", message: "Add \(name) in T3 Code first")
    }

    /// The agent and its model by name: T3 Code refuses to start one without a default.
    func selection(for agent: HandoffAgent, quick: Bool = false) -> [String: Any]? {
        guard let provider = t3Providers.first(where: { $0.agent == agent }), let model = provider.models.first else { return nil }
        var selection: [String: Any] = ["instanceId": provider.id, "model": model.id]
        if quick, !model.efforts.isEmpty { selection["options"] = model.efforts.map { ["id": $0, "value": "low"] } }
        return selection
    }

    private func upload(_ task: Block) async throws -> [[String: Any]] {
        var sent: [[String: Any]] = []
        for file in store.attachments(for: task.id).prefix(8) {
            let isImage = ["image/png", "image/jpeg", "image/gif", "image/webp"].contains(file.contentType)
            guard let data = HandoffFolder.read(MediaStore.shared.url(for: file.filename), limit: 10 * 1024 * 1024) else { continue }
            let type = file.contentType.isEmpty ? "application/octet-stream" : file.contentType
            let place = try await t3.call("t3_attachment_prepare_upload", ["upload": [
                "type": isImage ? "image" : "file", "name": file.displayName, "mimeType": type, "sizeBytes": data.count,
            ]])
            guard let id = place["attachmentId"] as? String, let address = place["uploadUrl"] as? String else { continue }
            try await t3.upload(data, to: address)
            sent.append(["type": isImage ? "image" : "file", "id": id, "name": file.displayName, "mimeType": type, "sizeBytes": data.count])
        }
        return sent
    }

    /// An unsent chat in the right project, opened with the prompt in it, for
    /// someone who'd rather press Return themselves.
    func openThread(_ id: UUID, prompt: String, facts: HandoffPlace.Facts?) async {
        guard let handoff = live[id], let task = store.block(id: id), mayGo(id, handoff) else { return }
        do {
            // Without a mode it would get the project's own, which can be full access.
            var arguments: [String: Any] = ["title": HandoffText.oneLine(task.text, 120), "runtimeMode": "auto", "clientRequestId": "openlist-\(handoff.id.uuidString)"]
            if let facts { arguments["projectId"] = try await project(facts).id } else { arguments["scratch"] = true }
            guard mayGo(id, handoff) else { return }
            let made = try await t3.call("t3_thread_launch", arguments)
            guard let threadID = made["threadId"] as? String, let link = made["link"] as? String else { throw T3Failure(message: "T3 Code didn’t open.") }
            // Undone or given to another agent meanwhile: nobody needs this chat.
            guard mayGo(id, handoff) else { return await putAway(threadID) }
            guard let url = HandoffLink.thread(link, prompt: prompt), system.open(url) else { throw T3Failure(message: "T3 Code didn’t open.") }
            live[id]?.thread = Handoff.Thread(id: threadID, link: link)
            save()
            follow(id)
        } catch {
            guard isWanted(id, handoff) else { return }
            guard let url = HandoffLink.url(.t3, prompt: prompt, folder: nil, repository: facts?.repository), system.open(url) else {
                return fail(id, "T3 Code didn’t open", detail: (error as? T3Failure)?.message)
            }
            // Opened without Openlist's connection, it can't say how it's going.
            live[id]?.canReport = false
        }
    }

    // MARK: Following

    func stopFollowing() {
        for task in followers.values { task.cancel() }
        followers.removeAll()
        pendingReads.removeAll()
        suggestionStream?.wake.finish()
        suggestionStream = nil
        t3Events.stop()
        reconnect?.cancel()
        reconnect = nil
    }

    /// Restore a broken stream when the person returns. On older T3s a question
    /// may have been answered in T3 itself since Openlist was last in front.
    func resumeT3() {
        reconnect?.cancel()
        reconnect = nil
        let existing = t3Events.threads
        observeT3(resume: true)
        if t3Events.legacy {
            for (id, thread) in existing where t3Events.threads[id] == thread && followers[id] == nil {
                readT3(id)
            }
        }
    }

    /// Recompute the filter locally. An unchanged set never touches the server.
    func observeT3(resume: Bool = false) {
        guard isEnabled(.t3), t3State == .on, t3.isConnected(at: system.now()) else {
            if !t3Events.threads.isEmpty || t3Events.legacy || t3Events.suspended { stopFollowing() }
            return
        }
        var threads = live.compactMapValues { handoff -> String? in
            guard !handoff.isOver, !handoff.waits, isEnabled(handoff.agent), let thread = handoff.thread,
                  handoff.isWorking || handoff.state == .opened ||
                  (handoff.state == .needsYou && (thread.runID == nil || thread.endedRunID != thread.runID)) else { return nil }
            return thread.id
        }
        if let suggestionStream { threads[suggestionStream.id] = suggestionStream.thread }
        if threads.isEmpty {
            reconnect?.cancel()
            reconnect = nil
        }
        for (id, thread) in t3Events.threads where threads[id] != thread {
            followers.removeValue(forKey: id)?.cancel()
            pendingReads.remove(id)
        }
        t3Events.watch(threads, client: t3, resume: resume) { [weak self] update in
            guard let self else { return }
            switch update {
            case .read(let id):
                if let suggestionStream, suggestionStream.id == id {
                    suggestionStream.wake.yield(())
                } else { readT3(id) }
            case .signedOut: signedOutOfT3()
            case .disconnected:
                suggestionStream?.wake.finish()
                // One recovery attempt during work. A closed app, a sleeping
                // Mac or a failed stream must never start a reconnect loop.
                guard reconnect == nil, t3Events.threads.keys.contains(where: { live[$0]?.isWorking == true }) else { return }
                reconnect = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let self, t3Events.suspended else { return }
                    observeT3(resume: true)
                }
            }
        }
    }

    private func signedOutOfT3() {
        t3State = .failed(T3Failure.signedOut.message)
        t3Providers = []
        stopFollowing()
    }

    /// A launch, a reply or reattaching to a chat can race a milestone.
    func follow(_ id: UUID) {
        let known = t3Events.threads[id]
        observeT3(resume: true)
        if known != nil, known == t3Events.threads[id], followers[id] == nil, t3Events.ready { readT3(id) }
    }

    /// Coalesce bursts into at most one more read after the current one.
    private func readT3(_ id: UUID) {
        guard let threadID = t3Events.threads[id], let current = live[id],
              !sendingReplies.contains(current.id), current.thread?.id == threadID else { return }
        guard followers[id] == nil else { pendingReads.insert(id); return }
        followers[id] = Task { [weak self] in
            defer { if !Task.isCancelled { self?.followers[id] = nil } }
            var failures = 0
            var endedRun: String?
            while let self, !Task.isCancelled, t3Events.threads[id] == threadID,
                  let thread = live[id]?.thread, thread.id == threadID {
                pendingReads.remove(id)
                let activeRun: String?
                do {
                    activeRun = try await catchUp(id, thread)
                    failures = 0
                } catch let failure as T3Failure where failure == .signedOut {
                    return signedOutOfT3()
                } catch let failure as T3Failure where failure.code == "thread_not_found" {
                    return fail(id, "The chat was closed")
                } catch {
                    guard !Task.isCancelled, live[id]?.isWorking == true, failures < 2 else { return }
                    failures += 1
                    try? await Task.sleep(for: .seconds(failures * 2))
                    continue
                }
                guard !Task.isCancelled else { return }
                observeT3()
                if pendingReads.contains(id) { continue }
                // Only copies without MCP Events need a bounded long wait,
                // and only while an actual run is in progress.
                guard t3Events.legacy, let run = activeRun, let handoff = live[id],
                      handoff.isWorking, handoff.thread?.runID == run else { return }
                let pause = min(40, max(0.2, legacyWait))
                let until = ContinuousClock.now.advanced(by: .seconds(pause))
                do {
                    let response = try await t3.call("t3_thread_wait", ["threadId": threadID, "runId": run, "timeoutMs": Int(pause * 1000)])
                    if response["timedOut"] as? Bool == true || endedRun == run {
                        try await Task.sleep(until: until, clock: .continuous)
                    } else { endedRun = run }
                } catch let failure as T3Failure where failure == .signedOut {
                    return signedOutOfT3()
                } catch {
                    try? await Task.sleep(until: until, clock: .continuous)
                }
            }
        }
    }

    private static let over: Set = ["completed", "failed", "interrupted", "cancelled", "rolled_back"]

    /// Return only a run the server currently identifies as active. Never
    /// start a legacy wait based on an old locally saved run ID alone.
    private func catchUp(_ id: UUID, _ thread: Handoff.Thread) async throws -> String? {
        // All of what happened first, then how it stands: after a night away
        // that's many pages, and the newest is what counts.
        var facts: [String: Any] = [:], items: [[String: Any]] = []
        var position = thread.position ?? -1, isMore = true
        while isMore {
            let page = try await t3.call("t3_thread_read", ["threadId": thread.id, "view": "activity", "afterPosition": position, "limit": 60, "maxCharsPerItem": 800])
            try Task.checkCancellation()
            guard let now = page["thread"] as? [String: Any], live[id]?.thread?.id == thread.id else { return nil }
            facts = now
            items = Array((items + (page["items"] as? [[String: Any]] ?? [])).suffix(200))
            guard let next = page["nextPosition"] as? Int, next > position else { break }
            position = next
            isMore = page["hasMore"] as? Bool == true
        }
        let status = facts["status"] as? String ?? "", run = facts["latestRunId"] as? String ?? ""
        if let branch = facts["branch"] as? String { live[id]?.thread?.branch = branch }
        if position >= 0 { live[id]?.thread?.position = position }
        // Each turn's end is heard once, whatever the person has done since.
        if Self.over.contains(status), live[id]?.thread?.endedRunID == run { return nil }
        if !run.isEmpty, run != live[id]?.thread?.runID {
            // The person sent something in T3 Code, or this chat's prompt at last.
            live[id]?.thread?.runID = run
            if live[id]?.isWorking != true { say(id, .prompt) }
        }
        for line in items.compactMap(Self.line) { say(id, .update, line) }
        switch status {
        case "idle":
            // An unsent or idle thread has no run to wait on, even when an
            // older saved assignment still has a run ID.
            live[id]?.thread?.runID = nil
            return nil
        case "completed": try await finish(id, thread, run)
        case "failed":
            let words = items.last { $0["type"] as? String == "error" }?["text"] as? String
            let isPlan = words.map { $0.localizedCaseInsensitiveContains("usage limit") || $0.localizedCaseInsensitiveContains("rate limit") } ?? false
            live[id]?.thread?.endedRunID = run
            fail(id, isPlan ? "Its plan is used up" : "Something went wrong", detail: words.map { HandoffText.oneLine($0) })
        case "interrupted", "cancelled", "rolled_back":
            live[id]?.thread?.endedRunID = run
            say(id, .interrupted)
        default:
            guard (facts["pendingRequestCount"] as? Int ?? 0) > 0 else {
                guard T3Client.isActive(status), !run.isEmpty else { return nil }
                if live[id]?.state == .needsYou { say(id, .carriesOn); carryOn(id) }
                return run
            }
            try await ask(id, thread, items)
        }
        return nil
    }

    /// Something in the chat waits for the person: a question Openlist can
    /// pass on, or a permission only T3 Code can give.
    private func ask(_ id: UUID, _ thread: Handoff.Thread, _ items: [[String: Any]]) async throws {
        let open = try await t3.call("t3_pending_request", ["action": "list", "threadId": thread.id])
        try Task.checkCancellation()
        guard let request = (open["requestIds"] as? [String])?.first else {
            guard live[id]?.asksPermission != true else { return }
            let recent = items.last { $0["type"] as? String == "approval_request" }
            let command = items.last { $0["type"] as? String == "command_execution" }?["commandInput"] as? String
            var signal = signal(id, .asks, "Wants your OK in T3 Code")
            signal?.command = (recent?["text"] as? String ?? command).map { HandoffText.summary(HandoffLine.covered($0)) }
            if let signal { hear(signal) }
            return
        }
        guard live[id]?.thread?.requestID != request else { return }
        let facts = try await t3.call("t3_pending_request", ["action": "read", "threadId": thread.id, "requestId": request])
        try Task.checkCancellation()
        let questions = facts["questions"] as? [[String: Any]] ?? []
        guard let question = questions.first, let key = question["id"] as? String, live[id]?.thread?.id == thread.id else { return }
        let options = question["options"] as? [[String: Any]] ?? []
        // Here there's one line and a few buttons. What doesn't fit them is answered in T3 Code.
        guard questions.count == 1, question["multiSelect"] as? Bool != true, options.count <= Self.options,
              !options.isEmpty || question["allowCustomAnswer"] as? Bool != false else {
            if let signal = signal(id, .asks, questions.count == 1 ? "Has a question in T3 Code" : "Has \(questions.count) questions in T3 Code") { hear(signal) }
            live[id]?.thread?.requestID = request
            return
        }
        var signal = signal(id, .report, question["question"] as? String ?? key)
        signal?.outcome = .question
        signal?.answers = options.map { HandoffText.oneLine($0["label"] as? String ?? $0["value"] as? String ?? "", HandoffText.answer) }
        if let signal { hear(signal) }
        live[id]?.thread?.requestID = request
        live[id]?.thread?.questionID = key
        live[id]?.thread?.values = options.map { $0["value"] as? String ?? $0["label"] as? String ?? "" }
    }

    /// As many answers as Claude Code gives a question at most.
    private static let options = 4

    private func finish(_ id: UUID, _ thread: Handoff.Thread, _ run: String) async throws {
        let ended = try await t3.call("t3_thread_wait", ["threadId": thread.id, "runId": run, "timeoutMs": 2_000])
        try Task.checkCancellation()
        guard ended["timedOut"] as? Bool != true else {
            // A settled notification can arrive just before the output is readable.
            throw T3Failure(message: "T3 Code is finishing its reply.")
        }
        // Its newest messages. Only this page also has the pull requests it opened.
        let page = try await t3.call("t3_thread_read", ["threadId": thread.id, "view": "messages", "limit": 5, "maxCharsPerItem": 6_000])
        try Task.checkCancellation()
        guard let handoff = live[id], handoff.thread?.id == thread.id else { return }
        let pulls = ((page["thread"] as? [String: Any])?["pullRequests"] as? [[String: Any]] ?? []).compactMap { $0["url"] as? String }
        // Only now that it's all been read: had T3 Code closed on the way, it would be read again.
        live[id]?.thread?.endedRunID = run
        if var report = HandoffResult.signal(ended["output"], agent: handoff.agent.rawValue, code: handoff.code, at: system.now()) {
            report.links = pulls + (report.links ?? []).filter { !pulls.contains($0) }
            return hear(report)
        }
        // No result in the shape that was asked for: its last message stands in.
        let last = (page["items"] as? [[String: Any]] ?? []).last { $0["type"] as? String == "assistant_message" }?["text"] as? String
        if var signal = signal(id, .ended, last.map { HandoffText.summary(HandoffLine.plain($0)) }) {
            signal.links = pulls
            hear(signal)
        }
    }

    private func signal(_ id: UUID, _ kind: HandoffSignal.Kind, _ text: String? = nil) -> HandoffSignal? {
        live[id].map { HandoffSignal(at: system.now(), agent: $0.agent.rawValue, code: $0.code, kind: kind, text: text) }
    }

    private func say(_ id: UUID, _ kind: HandoffSignal.Kind, _ text: String? = nil) {
        if let signal = signal(id, kind, text) { hear(signal) }
    }

    private func carryOn(_ id: UUID) {
        guard live[id]?.state == .needsYou else { return }
        live[id]?.carryOn("Going on", at: system.now())
    }

    /// A chat's item in a row's few words. Nil for what isn't news.
    static func line(_ item: [String: Any]) -> String? {
        let text = item["text"] as? String ?? ""
        switch item["type"] as? String {
        case "command_execution": return HandoffLine.update(tool: "Bash", input: ["command": item["commandInput"] as? String ?? String(text.trimmingPrefix("$ "))])
        case "file_change":
            let name = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            return HandoffLine.update(tool: "Edit", input: ["file_path": name])
        case "file_search": return "Looking around the project"
        case "web_search": return "Searching the web"
        case "subagent": return "Working with a helper"
        default: return nil
        }
    }

    // MARK: Writing to it, and stopping it

    /// Sends the person's words. The task is the agent's again at once, and
    /// comes back with why if they couldn't be sent.
    @discardableResult
    func send(_ words: String, for id: UUID, line: String, onSent: @escaping @MainActor () -> Void = {}) -> Bool {
        guard let handoff = live[id], handoff.background, !handoff.isOver, !handoff.asksPermission,
              let thread = handoff.thread else { return false }
        guard isEnabled(handoff.agent), isEnabled(.t3) else {
            workbench?.showTray("Enable this harness and T3 Code in Settings › Agents", icon: "power")
            return false
        }
        guard sendingReplies.insert(handoff.id).inserted else { return false }
        // A late read must not bring the previous answer back over a new turn.
        pendingReads.remove(id)
        followers.removeValue(forKey: id)?.cancel()
        Task {
            // Stop, pass and reassign can all happen before a reply arrives.
            @MainActor func current() -> Bool { live[id]?.id == handoff.id && live[id]?.thread?.id == thread.id }
            defer { sendingReplies.remove(handoff.id) }
            guard current() else { return }
            guard isEnabled(handoff.agent), isEnabled(.t3) else {
                workbench?.showTray("The selected harness is off", icon: "power")
                return
            }
            @MainActor func accepted(_ confirmation: String) {
                withdrawNews(handoff)
                withAnimation(NXMotion.snappy) { live[id]?.carryOn(confirmation, at: system.now()) }
                onSent()
                save()
            }
            #if DEBUG
            if ReviewSession.identifier != nil, let preview = system.previewReply {
                accepted(line)
                return preview(handoff, words)
            }
            #endif
            do {
                var confirmation = line
                if let request = thread.requestID, let question = thread.questionID {
                    try await t3.call("t3_pending_request", ["action": "respond", "threadId": thread.id, "requestId": request, "answers": [question: words]])
                } else {
                    // A schema requests a *new* result and forces a new turn in T3.
                    // Leave an active turn's schema intact so it can take direction.
                    var input: [String: Any] = ["threadId": thread.id, "message": words, "mode": "auto"]
                    if !handoff.isRunning { input["outputSchema"] = HandoffResult.schema }
                    let sent = try await t3.call("t3_thread_send", input)
                    guard current() else { return }
                    if let run = sent["runId"] as? String { live[id]?.thread?.runID = run }
                    if sent["delivery"] as? String == "queued" { confirmation = "Message queued for the next turn" }
                }
                guard current() else { return }
                accepted(confirmation)
            } catch {
                guard current() else { return }
                // Keep both the draft and any unanswered question for a retry.
                workbench?.showTray("Couldn’t confirm delivery. Check the chat before retrying.", icon: "exclamationmark.circle")
            }
            sendingReplies.remove(handoff.id)
            if isEnabled(handoff.agent), isEnabled(.t3) { follow(id) }
        }
        return true
    }

    func interrupt(_ handoff: Handoff) {
        guard let thread = handoff.thread else { return }
        Task {
            do { try await t3.call("t3_thread_interrupt", ["threadId": thread.id, "stop": true]) }
            catch let failure as T3Failure where failure.code == "thread_not_found" {}
            catch { workbench?.showTray("Couldn’t stop \(handoff.agent.name). Stop it in T3 Code", icon: "exclamationmark.triangle") }
        }
    }

    /// A chat nobody needs any more: stopped, and archived in T3 Code.
    func putAway(_ threadID: String) async {
        _ = try? await t3.call("t3_thread_interrupt", ["threadId": threadID, "stop": true])
        _ = try? await t3.call("t3_thread_organize", ["threadId": threadID, "action": "archive"])
    }
}
