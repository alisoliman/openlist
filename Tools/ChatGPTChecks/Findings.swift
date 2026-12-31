import Foundation

extension ChatGPTChecks {
    /// The caller supplies the isolated URLProtocol. No real account,
    /// model request or remote callback is involved.
    static func revisions(_ connection: ChatGPTConnection) async throws {
        let request = TaskHandoff(taskID: UUID(), listID: UUID(), title: "Outline a welcome",
                                  note: "Private original", instructions: "Very short", action: .enrich,
                                  agent: .chatGPT, model: "selected-model")
        let turn = TaskHandoff.Revision(draft: "Initial text", requests: ["Friendlier"])
        let payload = try request.input(revision: turn)
        require(!payload.contains("Private original") && !payload.contains(request.taskID.uuidString)
                && payload.contains("Initial text") && payload.contains("Friendlier"), "Incorrect revision boundary")
        rejects(.invalidReply) { _ = try work(.enrich, agent: .dot).input(revision: turn) }
        rejects(.invalidReply) { _ = try work(.enrich, agent: .codex).input(revision: turn) }
        let list = HandoffReview(try HandoffDraft(text: #"{"tasks":["Keep","Drop"]}"#, action: .checklist))
        list.excluded = [1]
        require(list.revisionText == "Keep", "A removed step was sent back for revision")
        list.asTasks = true
        var checklist = ChatGPTConnection.Handoff(request: work(.checklist))
        checklist.previous = .init(list, started: .now)
        let revised = checklist.review(of: try HandoffDraft(text: #"{"tasks":["New","Keep","Drop"]}"#, action: .checklist))
        require(revised.asTasks && revised.excluded == [2] && revised.revisionText == "New\nKeep",
                "A new draft reset the destination or selected a previously rejected step")
        let original = ChatGPTConnection.Handoff(request: request)
        let draft = HandoffReview(try HandoffDraft(text: "Initial text", action: .enrich))
        connection.install(original)
        connection.receive(original, state: .result(draft))
        draft.pendingChange = "Unsent edit"
        let unsent = try JSONEncoder().encode(HandoffJournal.Job(connection.handoffs[request.taskID]!))
        require(!String(decoding: unsent, as: UTF8.self).contains("Unsent edit") && draft.revisionText == "Initial text",
                "Unsent changes belong only to the current editor and full review")
        connection.currentTask = { _ in false }
        require(!connection.refine(original, change: "Another"), "A changed task was revised")
        connection.currentTask = { _ in true }
        defer { connection.currentTask = nil }
        require(!connection.refine(original, change: "\n ") && !connection.refine(original, change: String(repeating: "x", count: 32_000)),
                "A blank or oversized revision replaced the draft")
        require(connection.refine(original, change: "Friendlier") && !connection.refine(original, change: "Stale"),
                "A turn was duplicated or rejected")
        let id = request.taskID
        let running = connection.handoffs[id]!
        let persisted = try JSONEncoder().encode(HandoffJournal.Job(running))
        let interrupted = try JSONDecoder().decode(HandoffJournal.Job.self, from: persisted).restored()
        guard case .failed(.interrupted) = interrupted.state, interrupted.previous?.result == draft.result,
              interrupted.changes == ["Friendlier"] else { fatalError("An interrupted change lost the original or resumed a paid call") }
        require(connection.restoreDraft(running), "Could not cancel a revision")
        guard let kept = connection.handoffs[id], case .result(let restored) = kept.state,
              kept.changes.isEmpty, restored.result == draft.result else { fatalError("Cancel didn't restore the original") }
        require(connection.refine(kept, change: "Friendlier"), "Couldn't resubmit after cancelling")
        try await eventually("Revision did not return") { connection.handoffs[id]?.inProgress == false }
        guard let latest = connection.handoffs[id], case .result(let response) = latest.state,
              response.result.note == "Second version", latest.canRestore else { fatalError("Lost the latest version") }
        require(!connection.restoreDraft(running) && connection.restoreDraft(latest), "A stale restore replaced a new version")
        guard let final = connection.handoffs[id], case .result(let prior) = final.state,
              prior.result == draft.result, !final.canRestore else { fatalError("Lost the previous version") }
        connection.discard(final)
    }

    static func comparisons() throws {
        let table = #"""
        City stays

        3 nights | 2 adults

        | Hotel | Location | Policy |
        |:---|---:|:---:|
        | Quay Lodge | Steps from ferries | Varies [1] |
        | Park \| View [2] | Near the gardens | Ask the hotel [2] |

        Rates not confirmed.
        """#
        let urls = ["https://example.org/a", "https://example.org/b"]
        let sources = urls.enumerated().map { HandoffDraft.Source($1, title: "Lodge \($0)", end: nil)! }
        var result = try HandoffDraft(text: table, action: .research, sources: sources, searched: true)
        guard let layout = result.findings, layout.blocks.count == 3, case .options(let rows) = layout.blocks[1] else {
            fatalError("Missing hotel comparison")
        }
        require(HandoffReview(result).preview == "Quay Lodge · Park | View [2]", "Queue flattened the comparison fields")
        require(rows.count == 2 && rows[0].fields.count == 2 && rows[1].title == "Park | View [2]", "Comparison rows shifted")
        require(rows[1].sourceIndices(count: 2) == [1] && rows[1].sourceIndices(count: 1).isEmpty, "Wrong source attached to a row")
        require(layout.sourcesOutsideOptions(count: 2).isEmpty && layout.sourcesOutsideOptions(count: 4) == [2, 3],
                "Only comparison sources without a row link need a separate entry")
        require(result.editableNote == """
        City stays

        3 nights | 2 adults

        Quay Lodge
        Location — Steps from ferries
        Policy — Varies [1]

        Park | View [2]
        Location — Near the gardens
        Policy — Ask the hotel [2]

        Rates not confirmed.
        """, "Saved comparison should preserve the facts, intro and caveats")
        require(layout.comparisonPreview?.first?.fields.first?.value == "Steps from ferries",
                "The task should preview the first fact in the original order")
        var shortlist = result
        shortlist.selection = [1]
        let kept = shortlist.noteToAppend
        require(layout.summary(selecting: [1]) == "Park | View [2]", "A review must preview just the shortlist")
        require(kept.contains("Park | View [1]") && kept.contains("Ask the hotel [1]") && kept.contains("Rates not confirmed.")
                && kept.contains("[1] Lodge 1\n\(urls[1])") && !kept.contains("Quay Lodge") && !kept.contains(urls[0]),
                "Keeping only the second option lost a warning or misattributed the remaining evidence")
        require(try JSONDecoder().decode(HandoffDraft.self, from: JSONEncoder().encode(shortlist)) == shortlist,
                "Lost the shortlist on restore")
        shortlist.selection = [99]
        require(shortlist.noteToAppend.isEmpty, "A stale selection silently saved all options")
        shortlist.selection = []
        require(shortlist == result, "Clearing a shortlist changed the original data")
        let multiple = try HandoffDraft(text: """
        First [2]
        Item | Policy
        --- | ---
        Alpha | Varies [1]
        Beta | Ask [2]
        Extra
        Other | Cost
        --- | ---
        Gamma | $5 [1]
        Delta | Unknown
        """, action: .research, sources: sources, searched: true)
        require(multiple.findings?.options.map(\.id) == [0, 1, 2, 3], "Tables reused option IDs")
        require(multiple.findings?.comparisonPreview == nil, "Don't summarize unrelated comparisons as one choice")
        var secondTable = multiple
        secondTable.selection = [2]
        require(secondTable.noteToAppend.contains("Gamma") && !secondTable.noteToAppend.contains("Alpha")
                && secondTable.noteToAppend.contains(urls[0]) && secondTable.noteToAppend.contains(urls[1]),
                "A citation used in the introduction vanished when dropping its row")
        secondTable.selection = [3]
        require(secondTable.noteToAppend.contains(urls[0]) && secondTable.noteToAppend.contains(urls[1]),
                "An unattributed option dropped potentially relevant links")
        let reopened = try JSONDecoder().decode(HandoffDraft.self, from: JSONEncoder().encode(result))
        require(reopened.findings != nil && reopened.noteToAppend.contains(urls[0]), "Comparison did not survive a relaunch")
        result.editableNote = reopened.editableNote
        require(result.findings != nil, "No-op edit removed the comparison")
        result.editableNote = "My choice [1]"
        require(HandoffReview(result).preview == "My choice [1]", "Queue showed the original options after editing")
        require(result.noteToAppend.hasPrefix("My choice [1]\n\n") && result.findings == nil, "Edited note used stale table data")
        for text in ["A | B\n--- | ---", "A | B\n--- | ---\n1 | 2 | 3", "A | B\n--- | ---\n | empty",
                     "Text | words\n---\nMore text", "X | Y\n--- | ---\n" + String(repeating: "A | B\n", count: 33)] {
            require(HandoffFindings(text) == nil, "Partial table changed user-visible text")
        }
        let compact = "Hotel | Location\n--- | ---\nHarbour | East"
        require(HandoffFindings(compact)?.text == "Harbour\nLocation — East", "No outer delimiters")
        let cited = try HandoffDraft(text: compact, action: .research,
                                      sources: [.init(urls[0], title: "Hotel", end: compact.count)!], searched: true)
        require(cited.noteToAppend == "Harbour\nLocation — East [1]\n\n[1] Hotel\n\(urls[0])",
                "A citation at the last cell should stay with its field")
        require(try HandoffDraft(text: table, action: .code).noteToAppend == table, "Reformatted literal code")
        let many = "Name | Cost\n--- | ---\nA | 10\nB | 20\nC | 25\nD | 35"
        require(HandoffFindings(many)?.optionSummary == "A · B · C · 1 more", "Long comparisons need a short preview")
        let list = HandoffReview(try HandoffDraft(text: #"{"tasks":["First","Second","Third"]}"#, action: .checklist))
        require(list.checklistLabel == "Review 3 items", "Unexpected checklist count")
        list.excluded = [1]
        require(list.checklistLabel == "2 of 3 selected" && list.preview == "First · Third", "Preview includes an excluded item")
        list.excluded = [0, 1, 2]
        require(list.preview == "Choose which items to keep.", "Empty selection still looks ready to apply")
    }
}
