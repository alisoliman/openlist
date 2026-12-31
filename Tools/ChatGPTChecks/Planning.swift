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
        let wishes = "Two adults, 14–17 March. Stay near the ferry."
        let directed = try HandoffPlan.request(title: sample, model: "test", bearer: "test", direction: wishes)
        let body = try JSONSerialization.jsonObject(with: directed.httpBody!) as! [String: Any]
        let messages = body["input"] as! [[String: String]]
        let data = try JSONDecoder().decode([String: String].self, from: Data(messages[0]["content"]!.utf8))
        require(data == ["title": sample, "request": wishes] && body["tools"] == nil && messages.count == 1,
                "Only the title and the person's own request belong in explicit planning")
        rejects(.invalidReply) {
            _ = try HandoffPlan.request(title: sample, model: "test", bearer: "test", direction: String(repeating: "a", count: 4097))
        }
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
        var alerts = 0
        connection.onAttention = { _ in alerts += 1 }
        planner.check = { title in
            sent.append(title)
            return title == sample ? valid : HandoffPlan(intent: .none, ask: "", questions: [])
        }
        require(!planner.automatic && !planner.suggest(first, automatic: true), "Auto sharing began without enabling it")
        planner.setAutomatic(true)
        require(connection.connected && planner.automatic && planner.entries.isEmpty, "Enabling scanned the library")
        require(!planner.suggest(first, automatic: true, direction: wishes), "An automatic check accepted additional text")
        require(planner.suggest(first, automatic: true) && !planner.suggest(first, automatic: true), "Duplicate capture")
        require(planner.suggest(second, automatic: true), "Second creation not queued")
        try await eventually("Serial planner stalled") { sent.count == 2 && planner.entries[second.taskID] == nil }
        require(sent == [sample, second.title] && alerts == 0 && connection.banner == nil && connection.handoffs.isEmpty, "Sent work or announced a no-match")
        let brief = planner.entries[first.taskID]!.brief!
        require(brief.missing == [0, 1] && !brief.canSend, "An untouched control supplied an answer")
        require(connection.attentionCount == 0 && connection.statusSummary == "1 suggestion",
                "An unrequested suggestion interrupted the user")
        var stay = HandoffFieldValue()
        let arrival = Date(timeIntervalSince1970: 1_820_000_000)
        let end = Calendar.current.date(byAdding: .day, value: 3, to: arrival)!
        stay.pickStayDay(arrival)
        require(stay.stayRange(in: .current) == nil && stay.nights == nil, "One click implied a stay")
        stay.pickStayDay(end)
        require(stay.nights == 3 && stay.stayRange(in: .current)?.upperBound == Calendar.current.startOfDay(for: end),
                "Two calendar clicks did not make a range")
        stay.pickStayDay(end)
        require(stay.nights == nil && stay.end == nil, "A fresh range silently carried over the last length")
        stay.pickStayDay(arrival)
        require(stay.start == Calendar.current.startOfDay(for: arrival) && stay.end == nil, "An earlier date didn't restart selection")
        stay.setNights(4)
        require(stay.stayRange(in: .current) != nil && stay.nights == 4, "Length and dates drifted apart")
        brief.answers[0].choose(.family)
        brief.answers[0].children = 2
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        let start = calendar.date(from: DateComponents(year: 2027, month: 3, day: 27))!
        brief.answers[1].setNights(3, calendar: calendar)
        require(!brief.canSend, "Nights without arrival are not a stay")
        brief.answers[1].arrive(start, calendar: calendar)
        require(brief.canSend && calendar.component(.day, from: brief.answers[1].end!) == 30, "Nights not linked across DST")
        require(connection.attentionCount == 0 && connection.hasWork, "An answered suggestion kept asking for attention")
        brief.answers[1].leave(calendar.date(byAdding: .day, value: 2, to: start)!, calendar: calendar)
        brief.answers[1].leave(start, calendar: calendar)
        require(brief.answers[1].nights == 2 && brief.instructions.contains("2 children"), "Check-out or party was dropped")
        var travelled = try JSONDecoder().decode(HandoffFieldValue.self, from: JSONEncoder().encode(brief.answers[1]))
        var pacific = Calendar(identifier: .gregorian)
        pacific.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        require(pacific.component(.day, from: travelled.localDay(travelled.start, in: pacific)!) == 27
                && travelled.reply(to: valid.questions[1]) == "2027-03-27 to 2027-03-29 · 2 nights", "Stay shifted after travel")
        travelled.setNights(4, calendar: pacific)
        require(travelled.reply(to: valid.questions[1]) == "2027-03-27 to 2027-03-31 · 4 nights", "Editing nights abroad moved arrival")
        var auckland = Calendar(identifier: .gregorian)
        auckland.timeZone = TimeZone(identifier: "Pacific/Auckland")!
        travelled.arrive(auckland.date(from: DateComponents(year: 2027, month: 4, day: 3))!, calendar: auckland)
        travelled.leave(calendar.date(from: DateComponents(year: 2027, month: 4, day: 6))!, calendar: calendar)
        require(travelled.reply(to: valid.questions[1]) == "2027-04-03 to 2027-04-06 · 3 nights", "Departure edited in another time zone")
        brief.answers[2].text = "-25"
        require(!brief.canSend, "Ignored invalid optional budget")
        brief.answers[2].text = "135,50"
        brief.answers[2].currency = "NZD"
        brief.answers[3].picks = ["Central", "Quiet"]
        brief.extra = "Near transit"
        require(brief.canSend && brief.instructions.contains("NZD 135.5") && brief.instructions.contains("Quiet, Central"), "Bad brief")
        connection.checkpoint()
        require(connection.workspaceNotice == nil, "Encrypted handoffs could not be saved")
        #if os(macOS)
        let attributes = try FileManager.default.attributesOfItem(atPath: workspace.journal.url.path)
        require(attributes[.posixPermissions] as? Int == 0o600, "Journal is not owner-only")
        #endif
        let bytes = try Data(contentsOf: workspace.journal.url)
        require(bytes.range(of: Data(sample.utf8)) == nil && bytes.range(of: Data(brief.extra.utf8)) == nil, "Unencrypted draft")
        let restored = workspace.connect()
        require(restored.planner.entries[first.taskID]?.brief?.instructions == brief.instructions && restored.planner.automatic,
                "Draft did not survive restart")
        require(restored.taskForAlert(brief.id) == first.taskID && restored.taskForAlert(first.taskID) == nil,
                "Restored question alert did not resolve by its opaque ID")
        var withdrawn: [UUID] = []
        restored.onWithdraw = { withdrawn.append($0) }
        restored.announce("A question", id: brief.id, taskID: first.taskID)
        let unrelated = UUID()
        restored.withdraw(unrelated)
        require(restored.banner?.id == brief.id, "Removing an unrelated update dismissed this question")
        restored.acknowledge(first.taskID)
        require(restored.banner == nil && withdrawn == [unrelated, brief.id], "Opening the question left an alert")
        require(restored.attentionCount == 0 && restored.statusSummary == "1 suggestion",
                "A restored suggestion became an assignment")
        restored.planner.dismiss(first.taskID)
        require(restored.taskForAlert(brief.id) == nil, "A dismissed alert opened another request")
        var submitted = ChatGPTConnection.Handoff(request: work(.research))
        submitted.sentBrief = .init(brief)
        submitted.state = .failed(.noSources)
        let stored = try JSONEncoder().encode(HandoffJournal.Job(submitted))
        let failed = try JSONDecoder().decode(HandoffJournal.Job.self, from: stored).restored()
        let correction = try failed.sentBrief?.restored()
        require(correction?.instructions == brief.instructions && correction?.answers == brief.answers,
                "Research retry lost the original controls or answers")
        let interrupted = ChatGPTConnection.Handoff(request: work(.code))
        guard case .failed(.interrupted) = try HandoffJournal.Job(interrupted).restored().state
        else { fatalError("A restart could reissue a billed request") }
        let revised = HandoffReview(try HandoffDraft(text: #"{"tasks":["First","Second"]}"#, action: .checklist))
        revised.excluded = [0]
        revised.asTasks = true
        var edited = ChatGPTConnection.Handoff(request: work(.checklist))
        edited.state = .result(revised)
        guard case .result(let again) = try HandoffJournal.Job(edited).restored().state,
              again.asTasks, again.excluded == [0] else { fatalError("Lost review decisions") }
        // Asking for another suggestion must never erase the checklist or
        // change its exclusions, even if a stale sheet finishes later.
        let candidate = HandoffCandidate(taskID: edited.request.taskID, listID: edited.request.listID, title: edited.request.title)
        restored.handoffs[candidate.taskID] = edited
        var checks = 0
        restored.planner.check = { title in
            checks += 1
            require(title == candidate.title, "The replacement used an old prompt")
            return valid
        }
        let replacement = try await restored.planner.alternative(candidate, replacing: edited.id, direction: wishes)
        guard case .proposed(let next) = replacement, next.plan.intent == .research, next.extra == wishes,
              case .result(let prior) = restored.handoffs[candidate.taskID]?.state, prior.excluded == [0] else {
            fatalError("Preparing research lost an edited checklist")
        }
        restored.discard(edited)
        do {
            _ = try await restored.planner.alternative(candidate, replacing: edited.id)
            fatalError("Replaced a stale draft")
        } catch is CancellationError {}
        require(checks == 1, "A stale draft sent a title")
        planner.dismiss(first.taskID)
        planner.delay = .seconds(30)
        require(planner.suggest(first, automatic: true), "Cannot queue a title")
        require(planner.entries[first.taskID]?.visibleInActivity == false && connection.runningCount == 0,
                "An automatic check flashed as work before there was anything to offer")
        planner.setAutomatic(false)
        require(planner.entries.isEmpty && sent.count == 2, "Continued sharing after opt-out")
        require(planner.suggest(second, automatic: false), "Manual checks should remain available")
        try await eventually("No-match never completed") { if case .noMatch = planner.entries[second.taskID]?.phase { true } else { false } }
        require(connection.attentionCount == 0, "An unmatched title should not add a badge")
        planner.dismiss(second.taskID)

        // A quota error is one connection issue. It should never leave a
        // backlog of failed tasks or swallow a request the user typed.
        planner.delay = .zero
        planner.setAutomatic(true)
        var blocked = 0
        planner.check = { _ in blocked += 1; throw ChatGPTError.limit }
        let third = HandoffCandidate(taskID: UUID(), listID: first.listID, title: "Plan the team lunch")
        require(planner.suggest(first, automatic: true) && planner.suggest(second, automatic: true) &&
                planner.suggest(third, automatic: false, direction: wishes), "Couldn't queue a mixed batch")
        try await eventually("A quota error should stop the batch") { planner.automaticFailure == .limit }
        guard case .failed(.limit) = planner.entries[third.taskID]?.phase else {
            fatalError("A blocked plan erased an explicit request")
        }
        require(blocked == 1 && planner.entries.count == 1 && planner.entries[third.taskID]?.direction == wishes &&
                connection.attentionCount == 0 && connection.runningCount == 0 && alerts == 0,
                "A failed automatic check created work or lost the typed request")
        planner.dismiss(third.taskID)
        planner.setAutomatic(false)
        require(planner.automaticFailure == nil, "Turning off title sharing left a stale alert")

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
