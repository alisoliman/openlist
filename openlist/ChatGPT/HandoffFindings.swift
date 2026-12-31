//
//  HandoffFindings.swift
//  openlist
//

import Foundation

/// A narrow reader for comparisons. The same fields feed the native review
/// and the plain-text note. Everything outside a complete table stays literal.
nonisolated struct HandoffFindings {
    struct Field {
        let label, value: String
    }

    struct Option: Identifiable {
        /// Ordinal across every table in this immutable response.
        let id: Int
        let title: String
        let fields: [Field]

        var text: String {
            ([title] + fields.map { "\($0.label) — \($0.value)" }).joined(separator: "\n")
        }

        func sourceIndices(count: Int) -> [Int] {
            var seen = Set<Int>()
            return text.matches(of: /\[(\d{1,3})\]/).compactMap { match in
                guard let number = Int(match.1), number > 0, number <= count, seen.insert(number).inserted else { return nil }
                return number - 1
            }
        }
    }

    enum Block {
        case prose(String)
        case options([Option])

        var text: String {
            switch self {
            case .prose(let text): text
            case .options(let rows): rows.map(\.text).joined(separator: "\n\n")
            }
        }
    }

    let blocks: [Block]

    /// Each option already has a link to every source it cites. Keep
    /// separate links for the introduction, caveats and other sources.
    func sourcesOutsideOptions(count: Int) -> [Int] {
        var linked = Set<Int>()
        for case .options(let options) in blocks {
            for option in options { linked.formUnion(option.sourceIndices(count: count)) }
        }
        return (0..<count).filter { !linked.contains($0) }
    }

    /// Show the options side by side in the queue. Their fields, caveats
    /// and links stay in the full comparison and saved note.
    var optionSummary: String { summary(selecting: []) }

    func summary(selecting selection: Set<Int>) -> String {
        let titles = options.filter { selection.isEmpty || selection.contains($0.id) }.map(\.title)
        guard !titles.isEmpty else { return "Check your selection." }
        let names = titles.prefix(3).joined(separator: " · ")
        return titles.count > 3 ? names + " · \(titles.count - 3) more" : names
    }

    var text: String { blocks.map(\.text).joined(separator: "\n\n") }

    var options: [Option] {
        blocks.flatMap { block in
            if case .options(let rows) = block { return rows }
            return []
        }
    }

    /// Only one short, consistent table can be summarized as a single
    /// decision inside the task. Leave mixed results in full review.
    var comparisonPreview: [Option]? {
        let tables = blocks.compactMap { block -> [Option]? in
            if case .options(let rows) = block { return rows }
            return nil
        }
        guard tables.count == 1, let rows = tables.first, (1...4).contains(rows.count),
              let label = rows.first?.fields.first?.label,
              rows.allSatisfy({ $0.fields.first?.label == label }) else { return nil }
        return rows
    }

    /// Keep surrounding context and caveats. Omit only sources cited
    /// exclusively by rows the user left behind. Number the retained links
    /// in their original order, including sources not attached to any row.
    func shortlist(_ selected: Set<Int>, sourceCount: Int) -> (text: String, sources: [Int])? {
        guard !selected.isEmpty, selected.isSubset(of: options.map(\.id)) else { return nil }
        let details = blocks.compactMap { block -> String? in
            if case .options(let rows) = block {
                let keep = rows.filter { selected.contains($0.id) }
                return keep.isEmpty ? nil : Block.options(keep).text
            }
            return block.text
        }.joined(separator: "\n\n")
        let references = Set(details.matches(of: /\[(\d{1,3})\]/).compactMap { Int($0.1) })
        let outside = Set(sourcesOutsideOptions(count: sourceCount))
        let kept = (0..<sourceCount).filter { references.contains($0 + 1) || outside.contains($0) }
        // If a row has no direct attribution, never guess which source to drop.
        if options.contains(where: { selected.contains($0.id) && $0.sourceIndices(count: sourceCount).isEmpty }) {
            return (details, Array(0..<sourceCount))
        }
        let indices = Dictionary(uniqueKeysWithValues: kept.enumerated().map { ($1 + 1, $0 + 1) })
        let text = details.replacing(/\[(\d{1,3})\]/) { match in
            guard let number = Int(match.1), let position = indices[number] else { return String(match.0) }
            return "[\(position)]"
        }
        return (text, kept)
    }

    init?(_ note: String) {
        guard note.utf8.count <= 64 * 1024, note.contains("|"), note.contains("---") else { return nil }
        let lines = note.components(separatedBy: "\n")
        var output = [Block]()
        var start = 0, cursor = 0, count = 0
        func flush(upTo end: Int) {
            let text = lines[start..<end].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { output.append(.prose(text)) }
        }

        while cursor + 2 < lines.count {
            guard lines[cursor + 1].contains("---"),
                  let headers = Self.cells(lines[cursor]),
                  headers.allSatisfy({ !$0.isEmpty && $0.count <= 80 }),
                  let markers = Self.cells(lines[cursor + 1]), markers.count == headers.count,
                  markers.allSatisfy({ $0.wholeMatch(of: /:?-{3,}:?/) != nil }) else {
                cursor += 1
                continue
            }
            var end = cursor + 2
            var rows = [Option]()
            while end < lines.count && lines[end].contains("|") {
                guard let values = Self.cells(lines[end]), values.count == headers.count,
                      let title = values.first, !title.isEmpty else { return nil }
                let fields = zip(headers.dropFirst(), values.dropFirst()).map { Field(label: $0, value: $1) }
                rows.append(Option(id: count, title: title, fields: fields))
                count += 1
                guard count <= 32 else { return nil }
                end += 1
            }
            guard !rows.isEmpty else { return nil }
            flush(upTo: cursor)
            output.append(.options(rows))
            cursor = end
            start = end
        }
        guard count > 0 else { return nil }
        flush(upTo: lines.count)
        blocks = output
    }

    private static func cells(_ line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("|") else { return nil }
        var values = [String]()
        var current = ""
        var escaped = false
        for character in trimmed {
            if character == "|" && !escaped {
                values.append(current.trimmingCharacters(in: .whitespaces))
                guard values.count <= 7 else { return nil }
                current = ""
            } else {
                if character == "|" && escaped { current.removeLast() }
                current.append(character)
            }
            escaped = character == "\\" && !escaped
        }
        if trimmed.hasPrefix("|") { values.removeFirst() }
        if !current.isEmpty { values.append(current.trimmingCharacters(in: .whitespaces)) }
        return (2...6).contains(values.count) ? values : nil
    }
}

nonisolated extension HandoffDraft {
    var findings: HandoffFindings? {
        sources.isEmpty ? nil : HandoffFindings(note)
    }

    /// The original stays intact across closing, reopening and a no-op edit.
    /// Once the user changes it, their edit is the new source of truth.
    var editableNote: String {
        get { findings?.text ?? note }
        set {
            if newValue != editableNote {
                selection = []
                note = newValue
            }
        }
    }
}
