//
//  SpokenCorrection.swift
//  openlist
//

import Foundation

/// What a sentence said after a task changes about it: a day, a deadline, a
/// list, the flag, labels or an estimate. "Make that Friday", "move that to
/// Home", or a sentence that only says such things ("It's for the Travel
/// list, due Sunday the 28th").
struct SpokenAmendment: Equatable {
    var schedule: ParsedSchedule?
    var deadline: Date?
    var listID: UUID?
    var priority: TaskPriority?
    var labels: [String] = []
    var estimateMinutes: Int?

    var isEmpty: Bool {
        schedule == nil && deadline == nil && listID == nil && priority == nil && labels.isEmpty && estimateMinutes == nil
    }

    /// `task` as amended: a day said replaces its day, a list its list, and
    /// so on; what isn't said stays.
    func applied(to task: SpokenTask, calendar: Calendar = .current) -> SpokenTask {
        var task = task
        if let schedule {
            task.snapshot.date = schedule.date
            task.snapshot.includesTime = schedule.includesTime
            task.snapshot.isSomeday = schedule.isSomeday
            task.snapshot.isEvening = schedule.isEvening
            if let recurrence = schedule.recurrence { task.snapshot.recurrence = recurrence }
        }
        if let deadline { task.snapshot.deadline = calendar.startOfDay(for: deadline) }
        if let listID { task.listID = listID }
        // "Make it urgent" flags it; "actually, not urgent" or "no rush"
        // takes the flag away (`SpokenCapture.flags`).
        if let priority {
            let flags = SpokenCapture.flags(priority)
            task.snapshot.priority = flags ? .high : .none
            task.snapshot.isFlagged = flags
        }
        for label in labels where !task.snapshot.labels.contains(label) { task.snapshot.labels.append(label) }
        if let estimateMinutes { task.snapshot.estimateMinutes = estimateMinutes }
        return task
    }
}

/// A correction said about the last task heard: "make that Friday", "make
/// that tomorrow", "move that to Home", "actually Friday" amend it;
/// "scratch that" and "delete that" drop it. Read from the words alone, as
/// `SpokenCapture` reads everything else, so Apple Intelligence never has to
/// understand them: `parts(of:)` takes them out of what was said before the
/// model reads it, and each applies to the task read before it.
enum SpokenCorrection: Equatable {
    case drop
    case amend(SpokenAmendment)

    /// What was said, in order: the words that are tasks, and the
    /// corrections between them. Sentences of tasks run together, a line each.
    enum Part: Equatable {
        case said(String)
        case correction(SpokenCorrection)
    }

    /// `transcript` as tasks said and the corrections said after them. A
    /// sentence that is a correction, or one that ends in one after a comma
    /// ("Call Manar tomorrow, make that Friday"), is taken out; so is a
    /// sentence after a correction that only says more about the task
    /// ("It's for the Travel list"), which, read alone, would be a task.
    static func parts(of transcript: String, vocabulary: SpokenCapture.Vocabulary, reference: Date) -> [Part] {
        var parts: [Part] = []
        let split = SpokenReading.sentences(in: transcript)
        for sentence in split.complete + [split.rest] {
            for clause in clauses(in: sentence, vocabulary: vocabulary, reference: reference) {
                switch clause {
                case let .said(words):
                    guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    if case .correction? = parts.last, parts.contains(where: { if case .said = $0 { true } else { false } }),
                       let amendment = amendment(in: words, vocabulary: vocabulary, reference: reference) {
                        parts.append(.correction(.amend(amendment)))
                    } else if case let .said(before)? = parts.last {
                        parts[parts.count - 1] = .said(before + "\n" + words.trimmingCharacters(in: .whitespaces))
                    } else {
                        parts.append(.said(words.trimmingCharacters(in: .whitespaces)))
                    }
                case .correction:
                    parts.append(clause)
                }
            }
        }
        return parts
    }

    /// A sentence as the task it says and the corrections it ends with, or
    /// the correction it is: "Call Manar tomorrow, make that Friday, move
    /// that to Home" is the task and two corrections, in order.
    static func clauses(in sentence: String, vocabulary: SpokenCapture.Vocabulary, reference: Date) -> [Part] {
        if let correction = read(sentence, vocabulary: vocabulary, reference: reference) { return [.correction(correction)] }
        var search = sentence.startIndex
        while let comma = sentence[search...].firstIndex(where: { $0 == "," || $0 == "—" || $0 == "–" }) {
            let after = sentence[sentence.index(after: comma)...]
            if let correction = read(String(after), vocabulary: vocabulary, reference: reference) {
                return clauses(in: String(sentence[..<comma]), vocabulary: vocabulary, reference: reference) + [.correction(correction)]
            }
            search = sentence.index(after: comma)
        }
        return [.said(sentence)]
    }

    /// The correction `clause` says, if it says one: it starts as one does
    /// ("make that", "move it", "actually", "scratch that") and says nothing
    /// else, so "make that cake for Friday" stays a task.
    static func read(_ clause: String, vocabulary: SpokenCapture.Vocabulary, reference: Date) -> SpokenCorrection? {
        var text = clause.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = text.last, ".!?,;:".contains(last) { text.removeLast() }
        text = SpokenText.replacing(interjections, in: text, with: "")
        guard !text.isEmpty else { return nil }
        if SpokenText.matches(dropPattern, in: text) { return .drop }
        for pattern in amendPatterns {
            guard let groups = SpokenText.groups(pattern, in: text), let body = groups[1] else { continue }
            guard let amendment = amendment(in: body, vocabulary: vocabulary, reference: reference) else { return nil }
            return .amend(amendment)
        }
        return nil
    }

    /// `tasks` with this correction made to the last of them; with none yet,
    /// there's nothing to correct.
    func apply(to tasks: inout [SpokenTask]) {
        guard !tasks.isEmpty else { return }
        switch self {
        case .drop: tasks.removeLast()
        case let .amend(amendment): tasks[tasks.count - 1] = amendment.applied(to: tasks[tasks.count - 1])
        }
    }

    private static let interjections = #"^(?:(?:no|oh|wait|sorry|um+|uh+|erm|er|hmm+|ok|okay|so|and|oops)\b[\s,.!]*)+"#

    private static let dropPattern = #"^(?:actually[\s,]+)?(?:(?:please\s+)?(?:scratch|delete|remove|cancel|forget|drop|strike|lose|undo)\s+(?:that|this|it|the\s+last\s+(?:one|task|thing)|the\s+last)(?:\s+(?:one|task))?(?:\s+(?:please|then|too))?|never\s?mind(?:\s+(?:that|the\s+last\s+one))?)$"#

    private static let amendPatterns = [
        #"^(?:actually[\s,]+)?(?:make|change|set|switch|move|put|file|push|bump)\s+(?:that|this|it|the\s+last\s+(?:one|task))(?:\s+one)?\s+(?:to\s+be\s+)?(.+)$"#,
        #"^actually[\s,]+(.+)$"#,
    ]

    /// What `body` changes, when it says nothing but a day, a deadline, a
    /// list, the flag, labels or an estimate.
    static func amendment(in body: String, vocabulary: SpokenCapture.Vocabulary, reference: Date) -> SpokenAmendment? {
        // "put it" first, so a list named alone after "to" reads as after "add".
        let cues = SpokenCapture.cues(in: "put it " + body, vocabulary: vocabulary)
        var rest = SpokenText.replacing(#"^\s*put\s+it\b"#, in: cues.remainder, with: " ")
        rest = SpokenCapture.spokenTimes(rest)
        var amendment = SpokenAmendment(listID: cues.listID, priority: cues.priority, labels: cues.labels,
                                        estimateMinutes: cues.estimateMinutes)
        // "make it urgent": the flag, said as the task's own would be.
        if amendment.priority == nil {
            let flagged = SpokenCapture.cues(in: "it's " + rest, vocabulary: SpokenCapture.Vocabulary())
            if let priority = flagged.priority {
                amendment.priority = priority
                rest = SpokenText.replacing(#"^\s*it'?s\b"#, in: flagged.remainder, with: " ")
            }
        }
        amendment.deadline = SpokenText.takeDeadline(from: &rest, reference: reference)
        // "to Friday", "for tomorrow": the day it's moved to.
        rest = SpokenText.replacing(#"^\s*(?:to|for|until|till|on)\s+"#, in: rest, with: "")
        let parse = CaptureParse(rest, parsesDates: true, reference: reference)
        amendment.schedule = parse.schedule
        var leftover = SpokenCapture.words(parse.title).filter { !ignorable.contains($0) }
        // A list named alone: "actually Home", "Home." Only its name: a
        // sentence that says more ("Home: call the plumber", "call mom at
        // home") is a task.
        if amendment.listID == nil, !leftover.isEmpty,
           let listID = SpokenCapture.list(named: leftover.joined(separator: " "), in: vocabulary.lists, exactly: true) {
            amendment.listID = listID
            leftover = []
        }
        guard leftover.isEmpty, !amendment.isEmpty else { return nil }
        return amendment
    }

    /// Words a correction can say beside what it changes.
    private static let ignorable: Set<String> = ["it", "that", "this", "one", "instead", "then", "please", "the", "a", "my", "our",
                                                 "list", "to", "for", "on", "in", "into", "be", "is", "s", "it's", "thanks", "rather",
                                                 "actually", "and", "also"]
}

/// What's been said so far as the Mac's voice card shows it while listening:
/// each finished sentence read into a task as it's said, with the
/// corrections and the sentences that only say more about a task ("It's
/// for the Travel list") applied to the task before them, and the words of
/// the sentence still being said, which aren't read yet.
struct SpokenReading {
    struct Heard {
        /// The sentence the task was first heard in, which stays its own as
        /// more is said, so the card keeps its row.
        var key: Int
        var task: SpokenTask
    }

    var tasks: [Heard] = []
    /// The words not read yet: the sentence still being said.
    var pending = ""

    /// Reads `text`. Until it's `final`, an unfinished last sentence waits
    /// as `pending`; once it is, that's read too.
    static func read(_ text: String, final: Bool, vocabulary: SpokenCapture.Vocabulary, reference: Date) -> SpokenReading {
        let split = sentences(in: text)
        var sentences = split.complete
        if final, !split.rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { sentences.append(split.rest) }
        var reading = SpokenReading(pending: final ? "" : split.rest.trimmingCharacters(in: .whitespacesAndNewlines))
        for (index, sentence) in sentences.enumerated() {
            for clause in SpokenCorrection.clauses(in: sentence, vocabulary: vocabulary, reference: reference) {
                switch clause {
                case let .correction(correction):
                    var tasks = reading.tasks.map(\.task)
                    correction.apply(to: &tasks)
                    reading.tasks = zip(reading.tasks, tasks).map { Heard(key: $0.key, task: $1) }
                case let .said(words):
                    let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !words.isEmpty else { continue }
                    if !reading.tasks.isEmpty,
                       let amendment = SpokenCorrection.amendment(in: words, vocabulary: vocabulary, reference: reference) {
                        reading.tasks[reading.tasks.count - 1].task = amendment.applied(to: reading.tasks[reading.tasks.count - 1].task)
                    } else if let task = SpokenCapture.task(from: words, vocabulary: vocabulary, reference: reference) {
                        reading.tasks.append(Heard(key: index, task: task))
                    }
                }
            }
        }
        return reading
    }

    /// The sentences in `text` that have ended, at a full stop, question or
    /// exclamation mark, semicolon or new line, and what follows the last.
    /// "a.m.", "Dr." and "3.5" don't end one.
    static func sentences(in text: String) -> (complete: [String], rest: String) {
        var complete: [String] = []
        var start = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            var ends = character.isNewline
            if ".!?;".contains(character), next == text.endIndex || text[next].isWhitespace {
                ends = character != "." || !isAbbreviation(text[start..<index])
            }
            if ends {
                let sentence = String(text[start..<(character.isNewline ? index : next)]).trimmingCharacters(in: .whitespaces)
                if !sentence.isEmpty { complete.append(sentence) }
                start = next
            }
            index = next
        }
        return (complete, String(text[start...]))
    }

    private static func isAbbreviation(_ before: Substring) -> Bool {
        let word = before.split(whereSeparator: { $0.isWhitespace }).last.map { $0.lowercased() } ?? ""
        return ["a.m", "p.m", "dr", "mr", "mrs", "ms", "st", "vs", "etc", "e.g", "i.e"].contains(word)
    }
}

/// The regular expressions spoken reading shares.
enum SpokenText {
    private static let cache = RegexCache(options: [.caseInsensitive])

    static func matches(_ pattern: String, in text: String) -> Bool {
        cache.regex(for: pattern)?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func replacing(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = cache.regex(for: pattern) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    /// The groups of the first match of `pattern` in `text` (0 is the whole match).
    static func groups(_ pattern: String, in text: String) -> [String?]? {
        guard let regex = cache.regex(for: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
    }

    private static let deadlineCue = #"(?:^|(?<=[\s,]))(?:(?:it'?s|it\s+is|which\s+is|that'?s|and\s+it'?s|with\s+a)\s+)?(?:due|deadline(?:\s+is)?|the\s+deadline\s+is)\s+(?:on\s+|by\s+|is\s+)?"#

    /// A deadline said ("due Sunday the 28th", "the deadline is Friday"),
    /// taken out of `text` with its words: the day after "due" or
    /// "deadline", wherever it is. A "due" with no day after it stays.
    static func takeDeadline(from text: inout String, reference: Date) -> Date? {
        guard let regex = cache.regex(for: deadlineCue) else { return nil }
        let whole = NSRange(text.startIndex..., in: text)
        for match in regex.matches(in: text, range: whole) {
            guard let cue = Range(match.range, in: text) else { continue }
            let after = String(text[cue.upperBound...])
            let parsed = DateParser.parse(after, reference: reference)
            guard var date = parsed.date,
                  let first = zip(parsed.consumedRanges, parsed.consumedParts).filter({ $0.1 == .day || $0.1 == .time })
                    .map(\.0).min(by: { $0.location < $1.location }),
                  first.location <= 1 else { continue }
            // Phrases a word or two on go with it: "Sunday the 28 February"
            // is the 28th, the date said outright over the weekday.
            let nsAfter = after as NSString
            var end = first.location + first.length
            while end < nsAfter.length {
                let tail = nsAfter.substring(from: end)
                let next = DateParser.parse(tail, reference: reference)
                guard let range = zip(next.consumedRanges, next.consumedParts).filter({ $0.1 == .day || $0.1 == .time })
                        .map(\.0).min(by: { $0.location < $1.location }),
                      range.location <= 6,
                      SpokenCapture.words((tail as NSString).substring(to: range.location)).allSatisfy({ ["the", "of", "on", "at"].contains($0) })
                else { break }
                if next.consumedParts.contains(.day), let day = next.date { date = day }
                end += range.location + range.length
            }
            guard let tail = Range(NSRange(location: end, length: nsAfter.length - end), in: after) else { continue }
            text = String(text[..<cue.lowerBound]) + " " + String(after[tail])
            return date
        }
        return nil
    }
}
