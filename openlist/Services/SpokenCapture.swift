//
//  SpokenCapture.swift
//  openlist
//

import Foundation

/// A task heard in speech, as voice capture shows it before Add: what saving
/// it makes (the `CaptureSnapshot` a typed capture saves) and the list the
/// speaker named, if they named one.
struct SpokenTask: Identifiable {
    let id = UUID()
    var snapshot: CaptureSnapshot
    /// A list the speaker named; nil files it where the capture is aimed.
    var listID: UUID?
}

extension SpokenTask {
    /// Chips for what Add saves: its day, time, repeat, labels, flag and
    /// estimate.
    func chips(now: Date = .now) -> [CaptureChip] {
        var chips: [CaptureChip] = []
        if let date = snapshot.date {
            chips.append(CaptureChip(id: "date", kind: .day, label: NXFormat.typedDay(date, now: now)))
            if snapshot.includesTime { chips.append(CaptureChip(id: "time", kind: .time, label: NXFormat.clock(date))) }
        }
        if let rule = snapshot.recurrence {
            chips.append(CaptureChip(id: "repeat", kind: .repeatRule, label: rule.displayText))
        }
        for label in snapshot.labels { chips.append(CaptureChip(id: "label-\(label)", kind: .label, label: label)) }
        if snapshot.priority != .none {
            // Saved as the one flag, whatever level was said.
            chips.append(CaptureChip(id: "priority", kind: .priority(snapshot.priority), label: "Flagged"))
        }
        let minutes = snapshot.estimateMinutes
        if minutes > 0 {
            chips.append(CaptureChip(id: "estimate", kind: .estimate,
                                     label: "\(minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes)m") estimate"))
        }
        return chips
    }
}

/// Reads what someone said as a capture: the filler around a task ("remind
/// me to", "um"), and the list, labels, priority and duration said in words
/// ("to my Kyoto trip list", "tag it travel", "it's urgent", "takes 15
/// minutes"), which typed capture reads from `#`, `!` and `~` tokens. Days
/// and times go to the typed capture's own `DateParser`, after spoken times
/// are put the way it reads them ("at 5" said aloud is 5pm).
///
/// It is the whole reading when Apple Intelligence is off, and grounds it
/// when on: the model only splits the words into tasks and titles them, and
/// everything else here is read from what was actually said, so a model
/// can't invent a list, a label or a date.
enum SpokenCapture {
    /// What the capture knows of the library to read speech against.
    struct Vocabulary {
        var lists: [(id: UUID, name: String)] = []
        var labels: [String] = []

        /// Names worth biasing the speech model towards.
        var contextualStrings: [String] {
            Array((lists.map(\.name) + labels).prefix(100))
        }
    }

    /// What `cues(in:vocabulary:)` read, and what's left to read dates and a
    /// title from.
    struct Cues {
        var priority: TaskPriority?
        var estimateMinutes: Int?
        var labels: [String] = []
        var listID: UUID?
        /// The words without the cues, filler and lead-in.
        var remainder: String
    }

    // MARK: Tasks

    /// Everything said, read as one task, as it is without Apple Intelligence.
    static func fallback(_ transcript: String, vocabulary: Vocabulary, reference: Date) -> [SpokenTask] {
        task(from: transcript, vocabulary: vocabulary, reference: reference).map { [$0] } ?? []
    }

    private static func reading(_ words: String, vocabulary: Vocabulary, reference: Date)
        -> (cues: Cues, deadline: Date?, parse: CaptureParse) {
        let cues = cues(in: words, vocabulary: vocabulary)
        let (remainder, deadline) = spokenTimes(cues.remainder, reference: reference)
        return (cues, deadline, CaptureParse(remainder, reference: reference, lists: vocabulary.lists))
    }

    /// One task from the words said about it. `title` is a model's reading
    /// of them, used in place of the words left once everything else is
    /// taken out, unless those words (from `ownWords`, the model's copy of
    /// just this task's) start with it and say more: "Email Priya" said as
    /// "email Priya about the hotel" is the latter. `when` is its reading of
    /// the day and time, used only when the words themselves name none (a
    /// language `DateParser` doesn't read).
    static func task(from said: String, title: String? = nil, ownWords: String? = nil, when: String? = nil,
                     vocabulary: Vocabulary, reference: Date) -> SpokenTask? {
        let (cues, deadline, parse) = reading(said, vocabulary: vocabulary, reference: reference)
        var schedule = parse.schedule
        var whenWords = parse.marks.filter { [.date, .time, .repeatRule].contains($0.kind) }
            .map { $0.raw.trimmingCharacters(in: CharacterSet(charactersIn: ".,")) }
        if schedule == nil, let when = when?.trimmingCharacters(in: .whitespacesAndNewlines), !when.isEmpty {
            let parsed = DateParser.parse(spokenTimes(when, reference: reference).text, reference: reference)
            if !parsed.isEmpty {
                schedule = parsed
                whenWords = [when]
            }
        }
        var name = title.map { without(whenWords, in: $0, reference: reference) }
            ?? tidyTitle(parse.title, removedDate: parse.schedule != nil)
        if title != nil, let ownWords {
            let ownParse = reading(ownWords, vocabulary: vocabulary, reference: reference).parse
            let own = tidyTitle(ownParse.title, removedDate: ownParse.schedule != nil)
            let short = words(name), long = words(own)
            if long.count > short.count, long.starts(with: short) { name = own }
        }
        guard !name.isEmpty else { return nil }
        var labels: [String] = []
        for label in cues.labels + parse.labels where !labels.contains(label) { labels.append(label) }
        let snapshot = CaptureSnapshot(
            title: name,
            date: schedule?.date,
            includesTime: schedule?.includesTime ?? false,
            recurrence: schedule?.recurrence,
            labels: labels,
            // Only urgency flags it (`flags`): "not urgent", "no rush" or a
            // low priority leave the title, and the task unflagged.
            priority: SpokenCapture.flags(cues.priority) ? .high : parse.isFlagged ? parse.priority ?? .none : .none,
            estimateMinutes: cues.estimateMinutes ?? parse.estimateMinutes ?? 0,
            isSomeday: schedule?.isSomeday ?? false,
            isEvening: schedule?.isEvening ?? false,
            isFlagged: SpokenCapture.flags(cues.priority) || parse.isFlagged,
            deadline: deadline.map { Calendar.current.startOfDay(for: $0) },
            source: .voice)
        return SpokenTask(snapshot: snapshot, listID: cues.listID ?? parse.listID)
    }

    /// A model's title without the day and time it was asked to leave out
    /// but kept anyway: only phrases also read from what was said, so a
    /// "Monday" that is part of the task's name stays.
    private static func without(_ whenWords: [String], in title: String, reference: Date) -> String {
        let said = Set(whenWords.map { $0.lowercased() })
        let parse = CaptureParse(title, parsesDates: true, reference: reference)
        var text = title
        for mark in parse.marks.reversed() where [.date, .time, .repeatRule].contains(mark.kind) {
            if said.contains(where: { $0.contains(mark.raw.lowercased()) }) { text.removeSubrange(mark.range) }
        }
        return tidyTitle(text, removedDate: text != title)
    }

    // MARK: Cues

    /// Reads the spoken list, labels, priority and duration out of `said`,
    /// and takes them, the lead-in and filler words out of what's left.
    static func cues(in said: String, vocabulary: Vocabulary) -> Cues {
        var text = " " + said + " "
        var cues = Cues(remainder: "")
        cues.priority = takePriority(from: &text)
        cues.estimateMinutes = takeEstimate(from: &text)
        cues.labels = takeLabels(from: &text, known: vocabulary.labels)
        let startsWithVerb = matches(addVerb, in: stripLeadIn(text))
        cues.listID = takeList(from: &text, lists: vocabulary.lists, afterAddVerb: startsWithVerb)
        text = stripLeadIn(text)
        // "Add call mum to my Family list": with the list read, the verb was
        // the request, not the task.
        if cues.listID != nil {
            text = replacing(addVerb, in: text, with: "")
            text = replacing(#",?\s*\b(?:put|add|file|save|stick|throw|move)\s+(?:it|this|that|them)\b"#, in: text, with: " ")
        }
        text = replacing(#"(?:^|(?<=[\s,]))(?:um+|uh+|uhm|erm|er|hmm+)(?=[\s,.!?]|$),?"#, in: text, with: " ")
        text = replacing(#"(?:\bplease|(?:^\s*|[,;.!?]\s*)(?:thanks|thank\s+you|thx|okay|ok|for\s+me))[\s.!]*$"#, in: text, with: "")
        cues.remainder = tidy(text)
        return cues
    }

    // MARK: Priority

    private static let predicate = #"(?:(?:it'?s|it\s+is|this\s+is|that'?s|make\s+it|mark\s+it(?:\s+as)?|flag\s+it(?:\s+as)?)\s+)"#
    private static let intensifier = #"(?:(?:very|really|super|extremely|quite)\s+)"#

    /// Whether what was said about a task's urgency flags it: urgent,
    /// important, a high priority. Openlist has one flag and no levels, so
    /// "not urgent", "no rush" and a low or medium priority are only taken
    /// out of the title.
    static func flags(_ priority: TaskPriority?) -> Bool { priority == .high }

    /// Low first, so "not urgent" is low rather than urgent.
    private static let priorityPatterns: [(TaskPriority, String)] = [
        (.low, #"\b\#(predicate)?(?:a\s+)?(?:low|lowest)[\s-]*priority\b"#),
        (.low, #"\b\#(predicate)?not\s+(?:urgent|important|a\s+priority)\b"#),
        (.low, #"\bno\s+rush\b"#),
        (.medium, #"\b\#(predicate)?(?:a\s+)?(?:medium|normal|mid|moderate)[\s-]*priority\b"#),
        (.high, #"\b\#(predicate)?(?:a\s+)?\#(intensifier)?(?:high|top|highest|urgent)[\s-]*priority\b"#),
        (.high, #"\bpriority\s+(?:one|1|high)\b"#),
        (.high, #"\b\#(predicate)\#(intensifier)?(?:urgent|important|critical|a\s+priority)\b"#),
        // On its own between commas or full stops: "…, urgent." "Important."
        (.high, #"(?:^|(?<=[,.;!?]))\s*\#(intensifier)?(?:urgent|important|critical)\s*(?=[,.;!?]|$)"#),
        (.high, #"\b(?:asap|a\.s\.a\.p\.?)"#),
        (.high, #"\burgently\b"#),
    ]

    private static func takePriority(from text: inout String) -> TaskPriority? {
        for (priority, pattern) in priorityPatterns where take(pattern, from: &text) != nil {
            return priority
        }
        return nil
    }

    // MARK: Estimate

    private static let amount = #"(?:\d+(?:[.,]\d+)?|\#(DateParser.numberNames))"#.replacingOccurrences(of: " ", with: #"\s+"#)
    private static let minuteAmount = #"\#(amount)[\s-]*(?:minutes?|mins?)"#
    private static let hours = #"\#(amount)[\s-]*(?:hours?|hrs?)(?:\s+and\s+(?:a\s+half|\#(minuteAmount)))?"#
    private static let duration = #"(half\s+an?\s+hour|\#(amount)\s+and\s+a\s+half\s+hours?|a\s+couple(?:\s+of)?\s+hours|\#(hours)|\#(minuteAmount))\b"#
    private static let hedge = #"(?:(?:about|around|roughly|approximately|like|maybe|only|just)\s+)"#

    private static let estimatePatterns = [
        #"^\s*take\s+\#(hedge)?\#(duration)\s+to\s+"#,
        #"\b(?:(?:it|this|that)\s+)?(?:(?:will|'ll|should|might|would|could)\s+)?(?:takes?|taking|lasts?|needs?)\s+\#(hedge)?\#(duration)"#,
        // "for 2 hours", "about 15 minutes"; "in 15 minutes" is a due time.
        #"(?<!\bin\s)\b(?:for|about|around|roughly|approximately)\s+\#(hedge)?\#(duration)"#,
    ]

    private static func takeEstimate(from text: inout String) -> Int? {
        for pattern in estimatePatterns {
            guard let groups = take(pattern, from: &text), let phrase = groups[1] else { continue }
            if let minutes = minutes(in: phrase) { return minutes }
        }
        return nil
    }

    /// Minutes in "15 minutes", "2 hours", "an hour and a half", "1.5 hrs",
    /// capped at the store's four-week limit.
    static func minutes(in phrase: String) -> Int? {
        let text = phrase.lowercased().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let cap = 60 * 24 * 28
        if text.hasPrefix("half a") { return 30 }
        if text.contains("couple") { return 120 }
        func quantity(_ phrase: String) -> Double? {
            guard let lead = phrase.range(of: amount, options: [.regularExpression, .anchored]) else { return nil }
            let word = String(phrase[lead])
            return DateParser.smallNumbers[word].map(Double.init) ?? Double(word.replacingOccurrences(of: ",", with: "."))
        }
        guard let number = quantity(text), number > 0 else { return nil }
        let isHours = matches(#"(?:hours?|hrs?)\b"#, in: text)
        var total = isHours ? number * 60 : number
        if let and = text.range(of: " and ") {
            let extra = String(text[and.upperBound...])
            total += extra.hasPrefix("a half") ? 30 : quantity(extra) ?? 0
        }
        return Int(min(total.rounded(), Double(cap)))
    }

    // MARK: Labels

    private static let notLabels: Set<String> = ["it", "this", "that", "them", "as", "with", "the", "a", "an", "to", "and", "under"]

    private static func takeLabels(from text: inout String, known: [String]) -> [String] {
        // "tag it travel and family": a label after "and" or a comma counts
        // only when it's one of the library's, so "tag it travel and call
        // mum" keeps its second task.
        let names = known.filter { !$0.isEmpty }.sorted { $0.count > $1.count }
            .map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        let word = #"[\p{L}\p{N}_-]+"#
        let first = names.isEmpty ? word : #"(?:\#(names))(?![\p{L}\p{N}_-])|\#(word)"#
        let labelWord = #"#?(\#(first))"#
        let more = names.isEmpty ? "()" : #"((?:\s*(?:,|\band\b|&)\s*#?(?:\#(names))\b)*)"#
        let patterns = [
            #"\b(?:tag(?:ged)?|label(?:l?ed)?)\s+(?:it|this|that|them)\s+(?:(?:as|with|under)\s+)?\#(labelWord)\#(more)"#,
            // Only hear "tag to" as "tag it" at a clause boundary, as in "Book flights, tag to travel".
            #"(?:^|[,;.!?])\s*tag\s+to\s+\#(labelWord)\#(more)"#,
            #"\b(?:tag(?:ged)?|label(?:l?ed)?)\s+(?:as|with|under)\s+\#(labelWord)\#(more)"#,
            #"\b(?:tagged|label(?:l?ed))\s+\#(labelWord)\#(more)"#,
            #"\bhash\s?tag\s+\#(labelWord)\#(more)"#,
            #"\b(?:with|under)\s+(?:the\s+|a\s+)?\#(labelWord)\s+(?:tag|label)\b()"#,
            #"(?<![\p{L}\p{N}])#(\#(first))()"#,
        ]
        var labels: [String] = []
        func add(_ raw: String) {
            let name = TaskLabel.normalize(raw).lowercased()
            guard !name.isEmpty, !notLabels.contains(name), !labels.contains(name) else { return }
            labels.append(name)
        }
        for pattern in patterns {
            while let groups = take(pattern, from: &text) {
                if let first = groups[1] { add(first) }
                for word in (groups[2] ?? "").components(separatedBy: CharacterSet(charactersIn: ",&#"))
                    .flatMap({ $0.components(separatedBy: " and ") }) {
                    add(word.trimmingCharacters(in: .whitespaces))
                }
            }
        }
        return labels
    }

    // MARK: List

    private static let addVerb = #"^\s*(?:please\s+)?(?:add|put|file|save|stick|throw|move|drop|place)\b\s*"#

    /// "to my Kyoto trip list", "on the Work list"; after "add" or "put", a
    /// list's name alone at the end: "add call mum to Family"; and a list's
    /// name of more than a word anywhere: "flights for the Kyoto trip".
    private static func takeList(from text: inout String, lists: [(id: UUID, name: String)], afterAddVerb: Bool) -> UUID? {
        let named = lists.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.name.count > $1.name.count }
        guard !named.isEmpty else { return nil }
        func pattern(_ list: (id: UUID, name: String)) -> String {
            list.name.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: #"\s+"#)
        }
        let names = named.map(pattern).joined(separator: "|")
        let preposition = #"\b(?:to|on|in|into|onto|under|for)\s+(?:(?:my|the|our|your)\s+)?"#
        if let groups = take(#"\#(preposition)(\#(names))(?:'s)?\s+(?:list|project|folder|page)\b"#, from: &text),
           let id = list(named: groups[1], in: named) {
            return id
        }
        var probe = text
        // In "drive to work and add milk to my shopping list", only "shopping" names the list.
        let candidate = #"(?:(?!\#(preposition))[\p{L}\p{N}'’ &-]){1,40}?"#
        if let groups = take(#"\#(preposition)(\#(candidate))\s+list\b"#, from: &probe),
           let id = list(named: groups[1], in: named) {
            text = probe
            return id
        }
        if afterAddVerb, let groups = take(#"\#(preposition)(\#(names))\s*(?=[.,;!?]|\s*$)"#, from: &text),
           let id = list(named: groups[1], in: named) {
            return id
        }
        // A list whose name is more than a word, mentioned with the task, is
        // where it goes, and its name stays in the title: "book flights for
        // the Japan trip". A one-word name is too often just a word: "drive to work".
        let phrases = named.filter { $0.name.split(whereSeparator: \.isWhitespace).count > 1 }.map(pattern)
        if !phrases.isEmpty,
           let groups = groups(#"\b(?:for|to|on|in|into|about)\s+(?:(?:my|the|our|your)\s+)?(\#(phrases.joined(separator: "|")))\b"#, in: text),
           let id = list(named: groups[1], in: named) {
            return id
        }
        return nil
    }

    /// The list `spoken` names: the same name, or the one list whose name
    /// contains it or is contained in it, singular or plural. `exactly`
    /// takes only the same name, singular or plural: "call mom at home" isn't
    /// Home.
    static func list(named spoken: String?, in lists: [(id: UUID, name: String)], exactly: Bool = false) -> UUID? {
        guard let spoken else { return nil }
        let heard = folded(spoken)
        guard heard.count >= 2 else { return nil }
        if let exact = lists.first(where: { folded($0.name) == heard }) { return exact.id }
        let singular = NextLibrary.singular(heard)
        if let match = lists.first(where: { NextLibrary.singular(folded($0.name)) == singular }) { return match.id }
        guard !exactly, heard.count >= 3 else { return nil }
        // Match whole words in either direction: "work" can mean "work projects", never "homework".
        let phrase = " \(heard) "
        let near = lists.filter {
            let name = folded($0.name)
            guard name.count >= 3 else { return false }
            let other = " \(name) "
            return phrase.contains(other) || other.contains(phrase)
        }
        return near.count == 1 ? near[0].id : nil
    }

    // MARK: Lead-in and times

    private static let leadIn = #"^\s*(?:(?:hey|hi|ok|okay|so|um+|uh+|er+|erm|well|oh|alright|all\s+right|please|and|also|then|right)\b[\s,]*)*(?:(?:can|could|would|will)\s+you\s+(?:please\s+)?)?(?:please\s+)?(?:remind\s+me\s+(?:to|that\s+i\s+(?:need|have)\s+to|about)|remember\s+to|don'?t\s+(?:let\s+me\s+)?forget\s+(?:to|about)|i\s+(?:really\s+|still\s+|also\s+)?(?:need|have|want|ought)\s+to|i'?ve\s+got\s+to|i\s+got\s+to|i\s+gotta|i\s+should(?:\s+probably|\s+really)?|i\s+must|i'?d\s+like\s+to|i'?m\s+(?:going\s+to|gonna)|i'?ll|we\s+(?:need|have)\s+to|we\s+should|note\s+to\s+self|(?:add|create|make|new)\s+(?:a\s+)?(?:new\s+)?(?:task|to-?do|reminder|item)(?:\s+(?:to|for|that\s+says|called))?|to-?do)\b[\s:,]*"#

    /// `text` without what a request to remember something starts with:
    /// "Remind me to", "I need to", "Add a task to", and the "um, so" before it.
    static func stripLeadIn(_ text: String) -> String {
        replacing(leadIn, in: text, with: "")
    }

    /// Spoken times written as `DateParser` reads them: "the 3rd of October"
    /// is "3 October", "5 o'clock" is "at 5", "at 230" is "at 2:30", and "at
    /// 5" or "at 2:30" said aloud is in the afternoon, from one to six, where
    /// a typed "at 5" is 5am.
    static func spokenTimes(_ text: String, reference: Date) -> (text: String, deadline: Date?) {
        var text = text
        text = replacing(#"\b(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)?\s+of\s+(\#(DateParser.monthNames))\b"#, in: text, with: "$1 $2")
        text = replacing(#"\b(?:at\s+)?(\d{1,2})\s*o'?\s*clock\b"#, in: text, with: "at $1")
        // The speech model writes "at two thirty" as "at 230". "By 2027"
        // and "around 1500 words" give no such clock cue.
        text = replacing(#"(\bat|@)\s+([01]?\d|2[0-3])([0-5]\d)\b(?!\s*(?:%|percent))"#, in: text, with: "$1 $2:$3")
        // In "at 5, due Friday morning", morning belongs to the deadline.
        let deadline = takeDeadline(from: &text, reference: reference)
        var meridiem = "pm"
        if matches(#"\bmorning\b"#, in: text) {
            let parts = DateParser.parse(text, reference: reference).consumedRanges
            if parts.contains(where: { (text as NSString).substring(with: $0).lowercased().hasSuffix("morning") }) { meridiem = "am" }
        }
        text = replacing(#"(\bat|\bby|\baround|@)\s+([1-6])(:[0-5]\d)?\b(?!\s*(?:[ap]\.?\s?m\b|:\d|[\d%]|(?:minutes?|mins?|hours?|hrs?|days?|weeks?|percent)\b))"#,
                         in: text, with: "$1 $2$3\(meridiem)")
        return (text, deadline)
    }

    // MARK: Deadline

    private static let deadlineCue = #"(?:^|(?<=[\s,]))(?:(?:it'?s|it\s+is|which\s+is|that'?s|and\s+it'?s|with\s+a)\s+)?(?:due|deadline(?:\s+is)?|the\s+deadline\s+is)\s+(?:on\s+|by\s+|is\s+)?"#

    /// A deadline said ("due Sunday the 28th", "the deadline is Friday"),
    /// taken out of `text` with its words: the day after "due" or
    /// "deadline", wherever it is. A "due" with no day after it stays.
    private static func takeDeadline(from text: inout String, reference: Date) -> Date? {
        guard let regex = cache.regex(for: deadlineCue) else { return nil }
        let whole = NSRange(text.startIndex..., in: text)
        for match in regex.matches(in: text, range: whole) {
            guard let cue = Range(match.range, in: text) else { continue }
            // A later clause can carry a more specific planned date.
            // Keep commas inside dates such as "Friday, September 25, 2026".
            let rest = text[cue.upperBound...]
            let boundary = rest.range(of: #"[;!?]|[,.]\s+(?!\d|(?:\#(DateParser.monthNames))\b)"#,
                                      options: [.regularExpression, .caseInsensitive])?.lowerBound ?? rest.endIndex
            let after = String(rest[..<boundary])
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
            text = String(text[..<cue.lowerBound]) + " " + after[tail] + rest[boundary...]
            return date
        }
        return nil
    }

    // MARK: Spans

    /// Each to-do's part of what was said, from where it starts to where the
    /// next one does, given the words each starts with (a model's copy of
    /// them). The first part runs from the start, so a lead-in goes with it;
    /// the last to the end, so a closing "It's urgent" is the last to-do's.
    /// Nil for a to-do whose words can't be found.
    static func spans(startingWith leads: [String], in transcript: String) -> [String?] {
        let spoken = wordRanges(transcript)
        var starts: [Int?] = []
        var cursor = 0
        for lead in leads {
            let words = wordRanges(lead).map(\.word)
            var found: Int?
            search: for count in [3, 2, 1] where count <= words.count {
                let first = Array(words.prefix(count))
                if count == 1, minorWords.contains(first[0]) { continue }
                guard spoken.count >= count, cursor <= spoken.count - count else { continue }
                for index in cursor...(spoken.count - count)
                where zip(first, spoken[index..<(index + count)]).allSatisfy({ sameWord($0, $1.word) }) {
                    found = index
                    break search
                }
            }
            starts.append(found)
            if let found { cursor = found + 1 }
        }
        let anchored = starts.compactMap { $0 }
        return starts.map { start in
            guard let start, let position = anchored.firstIndex(of: start) else { return nil }
            let lower = position == 0 ? transcript.startIndex : spoken[start].range.lowerBound
            let upper = position + 1 < anchored.count ? spoken[anchored[position + 1]].range.lowerBound : transcript.endIndex
            return String(transcript[lower..<upper])
        }
    }

    /// Whether `said` only says something about a to-do (when, how long, how
    /// urgent, which list or label) and names nothing to do.
    static func isOnlyCues(_ said: String, vocabulary: Vocabulary) -> Bool {
        let remainder = cues(in: said, vocabulary: vocabulary).remainder
        return words(remainder).allSatisfy { minorWords.contains($0) || fillerWords.contains($0) }
    }

    private static let fillerWords: Set<String> = ["oh", "also", "then", "so", "um", "uh", "s", "okay", "ok", "please",
                                                   "thanks", "and", "but", "yeah", "yes", "well", "just"]

    private static func sameWord(_ lhs: String, _ rhs: String) -> Bool {
        lhs == rhs || (lhs.count >= 4 && rhs.count >= 4 && lhs.prefix(4) == rhs.prefix(4))
    }

    /// Each word's folded form and where it is in `text`.
    private static func wordRanges(_ text: String) -> [(word: String, range: Range<String.Index>)] {
        text.split { !$0.isLetter && !$0.isNumber }.map { (folded(String($0)), $0.startIndex..<$0.endIndex) }
    }

    // MARK: Grounding

    /// Whether `text` came from `transcript`: two in three of its words
    /// that say something were said. A model's task that wasn't, such as its
    /// instructions' example, isn't the speaker's.
    static func isGrounded(_ text: String, in transcript: String) -> Bool {
        let heard = words(transcript)
        let all = words(text)
        let significant = all.filter { !minorWords.contains($0) }
        let said = significant.isEmpty ? all : significant
        guard !said.isEmpty else { return false }
        let found = said.filter { word in heard.contains { sameWord($0, word) } }
        return Double(found.count) / Double(said.count) >= 0.66
    }

    /// Words too common to show a title was said.
    private static let minorWords: Set<String> = ["the", "a", "an", "to", "and", "or", "of", "for", "in", "on", "at", "by",
                                                  "my", "me", "i", "it", "is", "be", "with", "up", "out", "about", "this",
                                                  "that", "some", "our", "your", "from", "into", "off"]

    static func words(_ text: String) -> [String] {
        folded(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Text

    /// A title as the list shows it: tidied, without a closing full stop,
    /// and starting with a capital, as the speech model writes a sentence.
    private static func tidyTitle(_ text: String, removedDate: Bool) -> String {
        var title = tidy(text)
        while let last = title.last, ".!,;:".contains(last) { title.removeLast() }
        // A joiner left behind by a date taken out after it: "report for".
        if removedDate { title = replacing(#"\s+(?:on|at|by|due|for)$"#, in: title, with: "") }
        guard let first = title.first, first.isLowercase else { return title }
        return first.uppercased() + title.dropFirst()
    }

    /// Single spaces, no space before punctuation or doubled punctuation, and
    /// no stray punctuation or dangling "and" at either end.
    static func tidy(_ text: String) -> String {
        var text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        text = replacing(#"\s+([,.;:!?])"#, in: text, with: "$1")
        text = replacing(#"([,.;:!?])(?:\s*[,.;:!?])+"#, in: text, with: "$1")
        text = replacing(#"^[\s,.;:!?-]+"#, in: text, with: "")
        text = replacing(#"(?:[\s,]+(?:and(?:\s+then)?|then|also|oh|so))+[\s.,!]*$"#, in: text, with: "")
        text = replacing(#"[\s,;:-]+$"#, in: text, with: "")
        return text.trimmingCharacters(in: .whitespaces)
    }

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

    /// Takes the first match of `pattern` out of `text`, leaving a space in
    /// its place, and returns its groups (0 is the whole match).
    private static func take(_ pattern: String, from text: inout String) -> [String?]? {
        guard let regex = cache.regex(for: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.range.length > 0, let whole = Range(match.range, in: text) else { return nil }
        let groups = (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
        text.replaceSubrange(whole, with: " ")
        return groups
    }
}

extension SpokenCapture.Vocabulary {
    /// The lists that take tasks, by the names they show, and every label.
    init(lists: [TaskList], labels: [TaskLabel]) {
        self.init(lists: lists.filter { !$0.isEffectivelyArchived }.map { ($0.id, $0.displayTitle) },
                  labels: labels.map(\.name))
    }
}

// MARK: - Saving

/// What `saveSpokenTasks` saved, and what it couldn't.
struct SpokenSave {
    var saved: [Block] = []
    /// Folded headings the tasks opened, to fold again on Undo.
    var opened: [UUID] = []
    var unsaved: [SpokenTask] = []
    var error: Error?
}

extension Store {
    /// Saves spoken tasks in the order they were said, each as its own
    /// capture (`saveCapture`): into the list it named while that list takes
    /// tasks, else `destinationID`, else Inbox. A task said without a day
    /// gets `undatedDay` (Today's capture makes one due today), and every
    /// task gets `labels` too (a label screen's own). A failure stops there,
    /// with the tasks before it saved and it and the rest returned unsaved.
    func saveSpokenTasks(_ tasks: [SpokenTask], destinationID: UUID?, undatedDay: Date? = nil, undatedEvening: Bool = false,
                         someday: Bool = false, labels: [String] = [], calendar: Calendar = .current) -> SpokenSave {
        var result = SpokenSave()
        for (index, task) in tasks.enumerated() {
            let named = task.listID.flatMap { list(id: $0) }.flatMap { $0.isEffectivelyArchived ? nil : $0 }
            let destination = named?.id ?? destinationID
            var snapshot = task.snapshot
            // A task said for someday stays there; the row's day is for the rest.
            if snapshot.date == nil, !snapshot.isSomeday, let undatedDay {
                snapshot.date = calendar.startOfDay(for: undatedDay)
                snapshot.includesTime = false
                snapshot.isEvening = undatedEvening
            } else if someday, snapshot.date == nil, snapshot.recurrence == nil {
                snapshot.isSomeday = true
            }
            for label in labels where !snapshot.labels.contains(label) { snapshot.labels.append(label) }
            let folded = (list(id: destination) ?? inboxList()).map { foldedSections(atEndOf: $0.id) } ?? []
            do {
                result.saved.append(try saveCapture(snapshot, destinationID: destination, calendar: calendar))
                result.opened += folded.filter { !$0.isCollapsed }.map(\.id)
            } catch {
                result.unsaved = Array(tasks[index...])
                result.error = error
                break
            }
        }
        return result
    }
}
