//
//  SpokenOutline.swift
//  OpenlistiOS
//

import Foundation

/// A task said with its steps and a note (`PhoneVoice`): "Plan the Vienna
/// trip: book flights, find a place in Neubau, check my passport. And note
/// that Robin wants a window seat." The title is what comes before the
/// colon; the steps are what follows it, split at commas and a last "and";
/// the note is a sentence that starts "note that" (or "and note…"). Read on
/// device, word by word as it's said, so the preview grows as steps come.
nonisolated struct SpokenOutline: Equatable {
    var title: String
    var steps: [String]
    var note: String?

    // Require a cue beyond the noun in "pens, note cards and tape".
    static let noteCue = #"(?:(?:and\s+)?(?:please\s+)?(?:make\s+a\s+)?note(?:\s+that|\s*:)|(?:and\s+|please\s+|make\s+a\s+)note)\s+"#

    /// The outline in `transcript`, or nil when it names no steps and no note.
    static func read(_ transcript: String) -> SpokenOutline? {
        var text = transcript.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "“”\"")))
        guard !text.isEmpty else { return nil }
        var note: String?
        if let match = text.range(of: #"(?i)(?:^|[.!?;,]\s*)\#(noteCue)"#,
                                  options: .regularExpression) {
            let said = clean(String(text[match.upperBound...]))
            if !said.isEmpty { note = sentence(said) }
            text = String(text[..<match.lowerBound])
        }
        var title = clean(text)
        var steps: [String] = []
        // The first colon that isn't a time's, as in "at 5:30".
        if let colon = title.range(of: #"(?<!\d):|:(?!\d)"#, options: .regularExpression) {
            let list = String(title[colon.upperBound...])
            title = clean(String(title[..<colon.lowerBound]))
            steps = split(list)
        }
        guard !steps.isEmpty || note != nil, !title.isEmpty else { return nil }
        return SpokenOutline(title: sentence(title), steps: steps.map(sentence), note: note)
    }

    /// "book flights, find a place in Neubau and check my passport": each
    /// step, the last after "and".
    private static func split(_ list: String) -> [String] {
        let parts = list.split(separator: ",").map { clean(String($0)) }.filter { !$0.isEmpty }
        guard let last = parts.last else { return [] }
        var steps = Array(parts.dropLast())
        let tail = last.replacingOccurrences(of: #"^(?i)and\s+"#, with: "", options: .regularExpression)
        if let and = tail.range(of: #"\s+and\s+"#, options: [.regularExpression, .caseInsensitive, .backwards]) {
            steps += [String(tail[..<and.lowerBound]), String(tail[and.upperBound...])].map(clean)
        } else {
            steps.append(tail)
        }
        return steps.map { $0.replacingOccurrences(of: #"^(?i)and\s+"#, with: "", options: .regularExpression) }
            .filter { !$0.isEmpty }
    }

    /// Without the spaces, quotes and full stop around it.
    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".!?;,“”\"")))
    }

    /// Its first letter capitalised, as a title or step is written.
    private static func sentence(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    /// What Add says it makes: "Add task, 3 steps and note".
    static func addTitle(tasks: Int, steps: Int, notes: Int) -> String {
        guard tasks == 1 else { return tasks == 0 ? "Add" : "Add \(tasks) tasks" }
        var parts = ["task"]
        if steps > 0 { parts.append(steps == 1 ? "1 step" : "\(steps) steps") }
        if notes > 0 { parts.append("note") }
        guard parts.count > 1 else { return "Add task" }
        return "Add " + parts.dropLast().joined(separator: ", ") + " and " + parts.last!
    }

    /// What the toast says Add made, the note too: "Added a task, 3 steps
    /// and a note to Inbox"; "Added to Inbox" for a task alone; several
    /// tasks, which may have gone to different lists, without the place.
    static func addedText(tasks: Int, steps: Int, notes: Int, place: String) -> String {
        var parts = [tasks == 1 ? "a task" : "\(tasks) tasks"]
        if steps > 0 { parts.append(steps == 1 ? "a step" : "\(steps) steps") }
        if notes > 0 { parts.append(notes == 1 ? "a note" : "\(notes) notes") }
        let made = parts.count == 1 ? parts[0] : parts.dropLast().joined(separator: ", ") + " and " + parts.last!
        guard tasks == 1 else { return "Added " + made }
        return parts.count == 1 ? "Added to \(place)" : "Added \(made) to \(place)"
    }
}
