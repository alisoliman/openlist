import Foundation

extension ChatGPTChecks {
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
