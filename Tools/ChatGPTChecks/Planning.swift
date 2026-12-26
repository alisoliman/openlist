import Foundation

extension ChatGPTChecks {
    struct Workspace {
        let suite = "Handoff-\(UUID().uuidString)"
        let location = FileManager.default.temporaryDirectory.appendingPathComponent("Openlist-\(UUID().uuidString)", isDirectory: true)
        let storage = MemoryAccounts()
        var journal: HandoffJournal { .init(url: location.appendingPathComponent("handoffs")) }

        init() {
            var account = ChatGPTAccounts()
            account.update(.init(id: "test", subject: "fiction", email: nil,
                                 tokens: .init(access: "", refresh: nil, idToken: "", expires: .distantFuture,
                                               scopes: ["resource.invoke", ChatGPTAuthorization.permission])))
            account.selected = "test"
            storage.value = account
        }

        func connect() -> ChatGPTConnection {
            let result = ChatGPTConnection(defaults: UserDefaults(suiteName: suite)!, journal: journal, storage: storage)
            result.setEnabled(true)
            result.currentTask = { _ in true }
            result.planner.delay = .zero
            return result
        }

        func remove() {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: location)
        }
    }

    static func eventually(_ reason: String, _ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        fatalError(reason)
    }

    static func planning() async throws {
        let sample = "Find hotels in Auckland"
        let request = try HandoffPlan.request(title: sample, model: "test", bearer: "test")
        let json = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        let input = json["input"] as! [[String: String]]
        let title = try JSONDecoder().decode([String: String].self, from: Data(input[0]["content"]!.utf8))
        require(title == ["title": sample] && input.count == 1 && json["tools"] == nil && json["store"] as? Bool == false,
                "The classification exceeded its title-only boundary")
        let valid = HandoffPlan(intent: .research, ask: "Compare three stays.", questions: [
            .init(kind: .guests, label: "Who’s staying?"),
            .init(kind: .stay, label: "When?"),
            .init(kind: .budget, label: "Per night?", required: false),
            .init(kind: .multiple, label: "Preferences?", options: ["Quiet", "Central"], required: false),
        ])
        let parsed = try HandoffPlan.parse(String(decoding: JSONEncoder().encode(valid), as: UTF8.self))
        require(parsed == valid, "Lost proposal schema")
        for bad in [
            HandoffPlan(intent: .none, ask: "Do this", questions: []),
            .init(intent: .research, ask: "", questions: []),
            .init(intent: .research, ask: "Search", questions: [.init(kind: .text, label: "Look at https://example.org")]),
            .init(intent: .note, ask: "Write it", questions: [.init(kind: .choice, label: "Tone", options: ["A", " a "])]),
            .init(intent: .note, ask: "Write it", questions: [.init(kind: .guests, label: "A"), .init(kind: .guests, label: "B")]),
            .init(intent: .note, ask: "Write it", questions: Array(repeating: .init(kind: .date, label: "Date"), count: 6)),
        ] {
            rejects(.invalidReply) { _ = try bad.validated() }
        }
        let workspace = Workspace()
        defer { workspace.remove() }
        let connection = workspace.connect()
        let planner = connection.planner
        let first = HandoffCandidate(taskID: UUID(), listID: UUID(), title: sample)
        let second = HandoffCandidate(taskID: UUID(), listID: UUID(), title: "Take bins out")
        var sent: [String] = []
        var prompts = 0
        connection.onSuggestion = { _ in prompts += 1 }
        planner.check = { title in
            sent.append(title)
            return title == sample ? valid : HandoffPlan(intent: .none, ask: "", questions: [])
        }
        require(!planner.automatic && !planner.suggest(first, automatic: true), "Auto sharing began without enabling it")
        planner.setAutomatic(true)
        require(connection.connected && planner.automatic && planner.entries.isEmpty, "Enabling scanned the library")
        require(planner.suggest(first, automatic: true) && !planner.suggest(first, automatic: true), "Duplicate capture")
        require(planner.suggest(second, automatic: true), "Second creation not queued")
        try await eventually("Serial planner stalled") { sent.count == 2 && planner.entries[second.taskID] == nil }
        require(sent == [sample, second.title] && prompts == 1 && connection.handoffs.isEmpty, "Sent work or announced a no-match")
        let brief = planner.entries[first.taskID]!.brief!
        require(brief.missing == [0, 1] && !brief.canSend, "An untouched control supplied an answer")
        brief.answers[0].choose(.family)
        brief.answers[0].children = 2
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        let start = calendar.date(from: DateComponents(year: 2027, month: 3, day: 27))!
        brief.answers[1].setNights(3, calendar: calendar)
        require(!brief.canSend, "Nights without arrival are not a stay")
        brief.answers[1].arrive(start, calendar: calendar)
        require(brief.canSend && calendar.component(.day, from: brief.answers[1].end!) == 30, "Nights not linked across DST")
        brief.answers[1].leave(calendar.date(byAdding: .day, value: 2, to: start)!, calendar: calendar)
        brief.answers[1].leave(start, calendar: calendar)
        require(brief.answers[1].nights == 2 && brief.instructions.contains("2 children"), "Check-out or party was dropped")
        brief.answers[2].text = "-25"
        require(!brief.canSend, "Ignored invalid optional budget")
        brief.answers[2].text = "135,50"
        brief.answers[2].currency = "NZD"
        brief.answers[3].picks = ["Central", "Quiet"]
        brief.extra = "Near transit"
        require(brief.canSend && brief.instructions.contains("NZD 135.5") && brief.instructions.contains("Quiet, Central"), "Bad brief")
        connection.checkpoint()
        let bytes = try Data(contentsOf: workspace.journal.url)
        require(bytes.range(of: Data(sample.utf8)) == nil && bytes.range(of: Data(brief.extra.utf8)) == nil, "Unencrypted draft")
        let restored = workspace.connect()
        require(restored.planner.entries[first.taskID]?.brief?.instructions == brief.instructions && restored.planner.automatic,
                "Draft did not survive restart")
        let interrupted = ChatGPTConnection.Handoff(request: work(.code))
        guard case .failed(.interrupted) = try HandoffJournal.Job(interrupted).restored().state
        else { fatalError("A restart could reissue a billed request") }
        let revised = HandoffReview(try HandoffResult(text: #"{"tasks":["First","Second"]}"#, action: .checklist))
        revised.excluded = [0]
        revised.asTasks = true
        var edited = ChatGPTConnection.Handoff(request: work(.checklist))
        edited.state = .result(revised)
        guard case .result(let again) = try HandoffJournal.Job(edited).restored().state,
              again.asTasks, again.excluded == [0] else { fatalError("Lost review decisions") }
        planner.dismiss(first.taskID)
        planner.delay = .seconds(30)
        require(planner.suggest(first, automatic: true), "Cannot queue a title")
        planner.setAutomatic(false)
        require(planner.entries.isEmpty && sent.count == 2, "Continued sharing after opt-out")
        require(planner.suggest(second, automatic: false), "Manual checks should remain available")
        try await eventually("No-match never completed") { if case .noMatch = planner.entries[second.taskID]?.phase { true } else { false } }
        planner.dismiss(second.taskID)
        var stale = false
        planner.eligible = { _ in !stale }
        planner.check = { _ in stale = true; return valid }
        require(planner.suggest(first, automatic: false), "Explicit check failed")
        try await eventually("An obsolete title got a suggestion") { planner.entries.isEmpty }
        connection.setEnabled(false)
        require(!connection.showsHandoffs && !planner.automatic && !FileManager.default.fileExists(atPath: workspace.journal.url.path),
                "Disabled connection retained the workspace")
    }
}
