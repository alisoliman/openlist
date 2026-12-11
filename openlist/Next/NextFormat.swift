//
//  NextFormat.swift
//  openlist
//

import Foundation

/// Wording shared by rows, the tray and the details card.
enum NXFormat {
    static var calendar: Calendar { Calendar.current }

    static func dayOffset(_ date: Date, now: Date = .now) -> Int {
        let start = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: start, to: day).day ?? 0
    }

    static func day(offset: Int, now: Date = .now) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) ?? now
    }

    /// `day` at the hour and minute of `time`, for a timed task moved to another day.
    static func day(_ day: Date, at time: Date) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    /// Days from today to "Next week", the coming Monday (`Store.nextWeekDay`).
    static func nextWeekOffset(now: Date = .now) -> Int {
        dayOffset(Store.nextWeekDay(from: now, calendar: calendar), now: now)
    }

    /// A late due day as the phone and the widgets say it, "3d late"
    /// (`CompactText.due`), so overdue reads the same on both; nil for today
    /// or later.
    static func late(_ date: Date, now: Date = .now) -> String? {
        let offset = dayOffset(date, now: now)
        return offset < 0 ? "\(-offset)d late" : nil
    }

    /// A late day in words, for VoiceOver: "3 days late", "1 day late".
    static func spokenLate(_ date: Date, now: Date = .now) -> String? {
        let days = -dayOffset(date, now: now)
        return days > 0 ? (days == 1 ? "1 day late" : "\(days) days late") : nil
    }

    /// "Today", "Tomorrow", "Yesterday", "Fri 25" within the week, else "3 Oct".
    static func dueLabel(_ date: Date?, now: Date = .now) -> String {
        guard let date else { return "No date" }
        return MomentText.day(date, now: now)
    }

    /// `dueLabel` within a sentence: "until tomorrow", "until Fri 25".
    static func dueInSentence(_ date: Date, now: Date = .now) -> String {
        MomentText.moment(date, includesTime: false, year: false, inSentence: true, now: now)
    }

    /// A moment in the plan or in history, the day as `dueLabel` names it, with
    /// the year when it isn't this one, and the clock: "Today 10:00", "Fri 25
    /// 10:00", "3 Oct 2025 10:00" (`MomentText.moment`).
    static func moment(_ date: Date, includesTime: Bool = true, inSentence: Bool = false, now: Date = .now) -> String {
        MomentText.moment(date, includesTime: includesTime, inSentence: inSentence, now: now)
    }

    /// `dueLabel`, with the year for a day past the week in another year, for
    /// dates that may be far off, like a reminder or a repeat's next days:
    /// `moment`'s day, without its time.
    static func dayLabel(_ date: Date, now: Date = .now) -> String {
        MomentText.day(date, now: now, year: true)
    }

    /// A day and time in the Due row's words, as the details' reminder chip
    /// pill reads: "Fri 25 09:00", in a sentence "today 09:00".
    static func dueAndClock(_ date: Date, inSentence: Bool = false, now: Date = .now) -> String {
        MomentText.moment(date, year: false, inSentence: inSentence, now: now)
    }

    /// A reminder macOS holds, as the Reminder tab says it: "Reminds you today
    /// 09:00", or for a timed task with no reminder of its own, "Reminds you
    /// at the due time, Fri 25 18:00".
    static func reminds(at date: Date, atDueTime: Bool, now: Date = .now) -> String {
        let when = dueAndClock(date, inSentence: true, now: now)
        return atDueTime ? "Reminds you at the due time, \(when)" : "Reminds you \(when)"
    }

    /// The Reminder tab's header for a timed task with no reminder of its
    /// own, which reminds you at its due time: "At the due time · Fri 25 18:00".
    static func atDueTime(_ due: Date, now: Date = .now) -> String {
        "At the due time · \(dueAndClock(due, now: now))"
    }

    /// A new due date as the tray and Changes name it: its day, and its time
    /// only when the change set that time. A timed task moved to another day
    /// keeps its time unnamed, as the design's date pills name only the day.
    static func dueChange(_ due: Date, includesTime: Bool, from old: Date?, oldIncludesTime: Bool,
                          now: Date = .now) -> String {
        let keepsTime = oldIncludesTime && old.map { clock($0) } == clock(due)
        return dueLabel(due, now: now) + (includesTime && !keepsTime ? " \(clock(due))" : "")
    }

    static func relativeDay(_ date: Date, now: Date = .now) -> String {
        let offset = dayOffset(date, now: now)
        if offset == 0 { return "today" }
        if offset == 1 { return "tomorrow" }
        if offset == -1 { return "yesterday" }
        if offset < 0 { return "\(-offset) days ago" }
        return "in \(offset) days"
    }

    /// A typed day as capture's chip names it: "Fri 25 · in 2 days". A day
    /// already named for its distance gives its date instead, "Tomorrow ·
    /// Thu 1", so the chip never says the same thing twice.
    static func typedDay(_ date: Date, now: Date = .now) -> String {
        let named = (-1...1).contains(dayOffset(date, now: now))
        return "\(dueLabel(date, now: now)) · " + (named ? date.formatted(.dateTime.weekday(.abbreviated).day())
                                                         : relativeDay(date, now: now))
    }

    /// A schedule typed in words, as capture's chips read it, in one line:
    /// "Fri 25 · in 2 days · 09:00 · Every week".
    static func typedSchedule(_ date: Date, includesTime: Bool, repeat rule: String? = nil, now: Date = .now) -> String {
        ([typedDay(date, now: now)] + (includesTime ? [clock(date)] : []) + [rule].compactMap(\.self))
            .joined(separator: " · ")
    }

    /// A typed when, as the type box's chip reads it: an evening as the
    /// date panel names it ("Tonight", "Tomorrow evening"), any other day
    /// as `typedSchedule`; then the repeat. Nil for one with no day.
    static func typedWhen(_ when: TaskWhen, repeat rule: String? = nil, now: Date = .now) -> String? {
        guard let date = when.date else { return nil }
        guard when.isEvening else { return typedSchedule(date, includesTime: when.includesTime, repeat: rule, now: now) }
        return ([when.description(now: now)] + [rule].compactMap(\.self)).joined(separator: " · ")
    }

    /// How long ago, in the unit a person would use: "just now", "5 min
    /// ago", "3 h ago", then calendar days, so a task done yesterday
    /// morning reads "yesterday" this evening rather than "2 days ago".
    static func relative(_ date: Date, now: Date = .now) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 45 { return "just now" }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(minutes) min ago" }
        if seconds < 86_400 { return "\(min(23, Int((seconds / 3600).rounded()))) h ago" }
        let days = max(1, -dayOffset(date, now: now))
        return days == 1 ? "yesterday" : "\(days) days ago"
    }

    static func clock(_ date: Date) -> String { MomentText.clock(date) }

    /// What was typed, echoed in a sentence that has only so much room, as
    /// the command palette's "No actions match …".
    static func short(_ text: String) -> String {
        text.count > 30 ? String(text.prefix(29)) + "…" : text
    }

    /// A task's, list's or file's name, whole, in quotes: the line it sits in
    /// cuts it to the room it has (Activity's rows, `NXChangeLabel`; the
    /// tray's two lines), not at a fixed length.
    static func quoted(_ text: String) -> String { "“\(text)”" }

    /// Files kept with a task as the tray names them: "Attached “a.pdf” to
    /// “Task”", or "Attached 3 files to “Task”", counting only those kept.
    static func attached(_ names: [String], to task: String) -> String {
        "Attached \(names.count == 1 ? quoted(names[0]) : "\(names.count) files") to \(task)"
    }

    /// "“a.pdf” and “b.pdf” could not be attached.", with the first one's
    /// reason: up to three names, or two and "N other files" past that.
    static func attachFailures(_ failures: [(name: String, error: Error)]) -> String? {
        guard let first = failures.first else { return nil }
        let named = failures.count > 3 ? 2 : failures.count
        var names = failures.prefix(named).map { quoted($0.name) }
        if failures.count > named { names.append("\(failures.count - named) other files") }
        let who = ListFormatter.localizedString(byJoining: names)
        return "\(who) could not be attached. \(first.error.localizedDescription)"
    }

    /// Elapsed time as the notch and the Stopped tray show it: "07:42", and "1:05:12" past an hour.
    static func mmss(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let hours = total / 3600
        let rest = String(format: "%02d:%02d", total % 3600 / 60, total % 60)
        return hours > 0 ? "\(hours):\(rest)" : rest
    }

    static func minutes(_ value: Int) -> String {
        value >= 60 && value % 60 == 0 ? "\(value / 60)h" : value > 60 ? "\(value / 60)h \(value % 60)m" : "\(value)m"
    }
}

/// The capture grammar: the tokens coloured as you type are exactly the ones
/// Return saves. Dates, times and repeat rules are whatever `DateParser` reads
/// (none while natural-language dates are off); labels, priority and
/// estimates are the design's tokens, and `@` names one of `lists`. A token
/// the writer said to keep as text (`literals`) is read as plain words.
struct CaptureParse {
    enum Kind: String { case repeatRule, date, time, label, priority, estimate, list }

    struct Mark {
        var kind: Kind
        var range: Range<String.Index>
        var raw: String
    }

    struct Segment: Identifiable {
        let id: Int
        var text: String
        var kind: Kind?
    }

    let text: String
    let marks: [Mark]
    let segments: [Segment]
    /// The text without its tokens: the title Return saves.
    let title: String
    /// The due date, time and repeat rule read from the text; nil when there are none.
    let schedule: ParsedSchedule?
    /// The list the first `@List` token names, and the name it goes by; nil without one.
    let listID: UUID?
    let listName: String?

    /// Labels need whitespace or the start before `#`, as in the store's capture draft,
    /// so `issue#42` and URL fragments stay plain text.
    private static let sources: [(Kind, String)] = [
        (.label, #"(?<!\S)#[\p{L}0-9_-]+"#),
        (.priority, #"!(?:high|med|medium|low|[1-3])\b"#),
        // A `!` on its own is the flag (PhoneCapture, MacCapture's hint bar).
        (.priority, #"(?<!\S)!(?!\S)"#),
        (.estimate, #"~\d+\s?(?:m|min|h)\b"#),
    ]

    /// Compiled once rather than on every keystroke.
    private static let patterns: [(Kind, NSRegularExpression)] = sources.compactMap { kind, pattern in
        (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])).map { (kind, $0) }
    }

    /// `lists` are those an `@` token can name, by the names they show.
    /// `literals` are tokens, as typed, to read as plain words wherever they
    /// appear (`literal(_:)`): the writer's way out of a word read wrongly.
    /// With `labels`, the names of the labels there are, a `#word` naming no
    /// label but one of `lists` names that list, as MacNewTask's `#home`
    /// does; without them every `#word` is a label.
    init(_ text: String, parsesDates: Bool = true, reference: Date = .now,
         lists: [(id: UUID, name: String)] = [], labels: [String]? = nil, literals: Set<String> = []) {
        self.text = text
        var marks: [Mark] = []
        for (kind, regex) in Self.patterns {
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range, in: text) else { continue }
                if marks.contains(where: { $0.range.overlaps(range) }) { continue }
                let raw = String(text[range])
                if literals.contains(Self.literal(raw)) { continue }
                marks.append(Mark(kind: kind, range: range, raw: raw))
            }
        }
        var listID: UUID?, listName: String?
        if let found = Self.listToken(in: text, lists: lists, avoiding: marks, literals: literals) {
            marks.append(Mark(kind: .list, range: found.range, raw: String(text[found.range])))
            listID = found.id
            listName = found.name
        } else if let labels, let index = marks.firstIndex(where: { mark in
            mark.kind == .label && Self.listNamed(mark.raw, among: lists, unlessLabel: labels) != nil
        }), let list = Self.listNamed(marks[index].raw, among: lists, unlessLabel: labels) {
            // `#home`: the first `#word` that's no label's name but a list's.
            marks[index].kind = .list
            listID = list.id
            listName = list.name
        }
        var schedule: ParsedSchedule?
        if parsesDates {
            // The tokens above are blanked with a character that is neither a
            // word nor a space, so a date phrase can't reach into or across
            // one; so are the words kept as text.
            let masked = NSMutableString(string: text)
            for mark in marks {
                let range = NSRange(mark.range, in: text)
                masked.replaceCharacters(in: range, with: String(repeating: "\u{FFFC}", count: range.length))
            }
            for range in Self.literalRanges(literals, in: masked as String) {
                masked.replaceCharacters(in: range, with: String(repeating: "\u{FFFC}", count: range.length))
            }
            let parsed = DateParser.parse(masked as String, reference: reference)
            if !parsed.isEmpty {
                schedule = parsed
                for (range, part) in zip(parsed.consumedRanges, parsed.consumedParts) {
                    guard var found = Range(range, in: text) else { continue }
                    // A space the phrase took with it stays plain text.
                    while !found.isEmpty, text[found.lowerBound].isWhitespace {
                        found = text.index(after: found.lowerBound)..<found.upperBound
                    }
                    while !found.isEmpty, text[text.index(before: found.upperBound)].isWhitespace {
                        found = found.lowerBound..<text.index(before: found.upperBound)
                    }
                    guard !found.isEmpty else { continue }
                    let kind: Kind = switch part {
                    case .recurrence: .repeatRule
                    case .day: .date
                    case .time: .time
                    }
                    marks.append(Mark(kind: kind, range: found, raw: String(text[found])))
                }
            }
        }
        marks.sort { $0.range.lowerBound < $1.range.lowerBound }
        var segments: [Segment] = []
        var cursor = text.startIndex
        for mark in marks {
            if mark.range.lowerBound > cursor {
                segments.append(Segment(id: segments.count, text: String(text[cursor..<mark.range.lowerBound])))
            }
            segments.append(Segment(id: segments.count, text: mark.raw, kind: mark.kind))
            cursor = mark.range.upperBound
        }
        if cursor < text.endIndex { segments.append(Segment(id: segments.count, text: String(text[cursor...]))) }
        var title = text
        for mark in marks.reversed() { title.removeSubrange(mark.range) }
        title = title.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        // A token taken from before a comma leaves no space before it:
        // "fix the tap @Home, first thing" is "fix the tap, first thing".
        if !marks.isEmpty { title = title.replacingOccurrences(of: #"\s+([,;:])"#, with: "$1", options: .regularExpression) }
        // A joiner left dangling before the date (on/at/by/due) goes with it:
        // "meet by friday" is "meet". So does one before a list ending the
        // line: "buy milk to @Groceries" is "buy milk".
        if schedule != nil {
            title = title.replacingOccurrences(of: #"\s+(?:on|at|by|due)\s*$"#, with: "",
                                               options: [.regularExpression, .caseInsensitive])
        }
        if let list = segments.firstIndex(where: { $0.kind == .list }),
           segments[(list + 1)...].allSatisfy({ $0.kind != nil || $0.text.allSatisfy(\.isWhitespace) }) {
            title = title.replacingOccurrences(of: #"\s+(?:to|into)\s*$"#, with: "",
                                               options: [.regularExpression, .caseInsensitive])
        }
        self.marks = marks
        self.segments = segments
        self.title = title.trimmingCharacters(in: .whitespaces)
        self.schedule = schedule
        self.listID = listID
        self.listName = listName
    }

    /// How a token typed as `raw` is kept among a draft's literals.
    static func literal(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Where each of `literals` stands as words of its own in `text`.
    private static func literalRanges(_ literals: Set<String>, in text: String) -> [NSRange] {
        literals.filter { !$0.isEmpty }.flatMap { literal in
            let pattern = #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: literal) + #"(?![\p{L}\p{N}])"#
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [NSRange]() }
            return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range)
        }
    }

    /// The first `@` that names one of `lists`, after a space or the start,
    /// the longest name it can be, so "@Japan trip" beats "@Japan": its
    /// range, `@` and all, and the list. A name runs to a space, the end or
    /// punctuation, so "@Home," names Home and "@Homework" doesn't.
    private static func listToken(in text: String, lists: [(id: UUID, name: String)], avoiding marks: [Mark],
                                  literals: Set<String>) -> (range: Range<String.Index>, id: UUID, name: String)? {
        let names = lists.map { (id: $0.id, name: $0.name.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.name.isEmpty }
            .sorted { $0.name.count > $1.name.count }
        guard !names.isEmpty else { return nil }
        var index = text.startIndex
        while let at = text[index...].firstIndex(of: "@") {
            index = text.index(after: at)
            guard at == text.startIndex || text[text.index(before: at)].isWhitespace else { continue }
            for list in names {
                guard let found = text.range(of: list.name, options: [.anchored, .caseInsensitive, .diacriticInsensitive],
                                             range: index..<text.endIndex) else { continue }
                let end = found.upperBound
                guard end == text.endIndex || text[end].isWhitespace || ",.;:!?)".contains(text[end]) else { continue }
                let range = at..<end
                guard !marks.contains(where: { $0.range.overlaps(range) }),
                      !literals.contains(literal(String(text[range]))) else { continue }
                return (range, list.id, list.name)
            }
        }
        return nil
    }

    /// The list a `#word` token names, when no label goes by that word: a
    /// list's name, ignoring case and accents, its spaces written as the
    /// word's `-` or `_` ("#side-projects").
    private static func listNamed(_ raw: String, among lists: [(id: UUID, name: String)],
                                  unlessLabel labels: [String]) -> (id: UUID, name: String)? {
        func fold(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        let word = fold(String(raw.dropFirst()))
        guard !word.isEmpty, !labels.contains(where: { fold($0) == word }) else { return nil }
        return lists.first { list in
            let name = fold(list.name.trimmingCharacters(in: .whitespaces))
            return name == word || name.replacingOccurrences(of: " ", with: "-") == word
                || name.replacingOccurrences(of: " ", with: "_") == word
        }
    }

    func first(_ kind: Kind) -> Mark? { marks.first { $0.kind == kind } }

    var labels: [String] { marks.filter { $0.kind == .label }.map { String($0.raw.dropFirst()).lowercased() } }

    /// `!high`/`!3`, `!med`/`!medium`/`!2` and `!low`/`!1`; nil without a token.
    var priority: TaskPriority? {
        guard let raw = first(.priority)?.raw else { return nil }
        switch raw.dropFirst().lowercased() {
        case "high", "3": return .high
        case "med", "medium", "2": return .medium
        case "low", "1": return .low
        default: return nil
        }
    }

    /// Whether the text flags the task: a `!` on its own, or a priority
    /// token, which now reads as the flag.
    var isFlagged: Bool { first(.priority) != nil }

    /// Minutes from `~45m`/`~2h`, capped at the store's four-week limit so a huge number can't overflow.
    var estimateMinutes: Int? {
        guard let raw = first(.estimate)?.raw else { return nil }
        let cap = 60 * 24 * 28
        let value = raw.compactMap(\.wholeNumberValue).reduce(0) { min($0 * 10 + $1, cap) }
        return min(raw.lowercased().contains("h") ? value * 60 : value, cap)
    }

    /// What Return saves, which the capture card's chips preview. A task with
    /// no date of its own is due today when `dueToday`; `labels` join the ones
    /// the text names, as a label screen's own label does.
    func snapshot(dueToday: Bool = false, labels extra: [String] = []) -> CaptureSnapshot {
        CaptureSnapshot(
            title: title,
            date: schedule?.isSomeday == true ? nil : schedule?.date ?? (dueToday ? NXFormat.day(offset: 0) : nil),
            includesTime: schedule?.includesTime ?? false,
            recurrence: schedule?.recurrence,
            labels: Array(Set(labels + extra)).sorted(),
            priority: priority ?? .none,
            estimateMinutes: estimateMinutes ?? 0,
            isSomeday: schedule?.isSomeday ?? false,
            isEvening: schedule?.isEvening ?? false,
            isFlagged: isFlagged)
    }

    /// When the text plans the task, in words, as PhoneCapture's understood
    /// line shows it: "Monday 7 December, 09:00", "Tonight", "Someday"; nil
    /// when it names no day.
    func understood(now: Date = .now, calendar: Calendar = .current) -> String? {
        schedule?.when?.description(now: now, calendar: calendar)
    }

    // MARK: List completion

    /// The `@` word being typed and the lists it could name, as PhoneCapture
    /// offers "Home" and "Home office" for `@Ho`.
    struct ListCompletion: Equatable {
        /// The `@` and what follows it, up to the cursor.
        let range: Range<String.Index>
        /// What's typed after the `@`.
        let query: String
        /// Lists whose name, or a word of it, starts with `query`; those
        /// whose name does first, then in the order given.
        let matches: [UUID]
    }

    /// The `@` word that ends at `cursor` (the end of `text` when nil), after
    /// a space or the start, and the `lists` it could name, ignoring case and
    /// accents. A name may have spaces, so "@Home of" still completes "Home
    /// office". Nil when there's no such word or nothing matches.
    static func listCompletion(in text: String, cursor: String.Index? = nil,
                               lists: [(id: UUID, name: String)]) -> ListCompletion? {
        let end = cursor ?? text.endIndex
        let before = text[..<end]
        var search = before.endIndex
        while let at = before[..<search].lastIndex(of: "@") {
            search = at
            guard at == before.startIndex || before[before.index(before: at)].isWhitespace else { continue }
            let query = String(before[before.index(after: at)...])
            guard !query.contains(where: \.isNewline) else { return nil }
            func folded(_ text: String) -> String {
                text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            }
            let typed = folded(query)
            let named = lists.filter { folded($0.name).hasPrefix(typed) }
            let worded = lists.filter { list in
                !named.contains { $0.id == list.id }
                    && folded(list.name).split(whereSeparator: \.isWhitespace).contains { $0.hasPrefix(typed) }
            }
            let matches = (named + worded).map(\.id)
            guard !matches.isEmpty else { return nil }
            return ListCompletion(range: at..<end, query: query, matches: matches)
        }
        return nil
    }

    /// `text` with the completion's `@` word replaced by `@name` and a space,
    /// so typing carries on after it.
    static func completing(_ completion: ListCompletion, with name: String, in text: String) -> String {
        var result = text
        let after = completion.range.upperBound < text.endIndex && text[completion.range.upperBound].isWhitespace
        result.replaceSubrange(completion.range, with: "@" + name + (after ? "" : " "))
        return result
    }

    /// The capture card's chips for `preview`, what this text saves, as the
    /// design's capChips: each token's where it was typed, a typed day as
    /// "Fri 25 · in 2 days", and Today first when the task is due today with
    /// no day typed and `forToday`. A time or repeat typed alone shows no day,
    /// unless the day it saves isn't today: a time already past, or a repeat's
    /// first day, which the design never saves.
    func chips(for preview: CaptureSnapshot, forToday: Bool, now: Date = .now) -> [CaptureChip] {
        var chips: [CaptureChip] = []
        var showsDay = false, showsTime = false, showsRepeat = false, showsPriority = false
        let typesDay = first(.date) != nil
        func day(_ date: Date) -> CaptureChip {
            let label = NXFormat.typedDay(date, now: now)
            return CaptureChip(id: "date-\(label)", kind: .day, label: label)
        }
        func impliedDay() {
            guard !typesDay, !showsDay, let date = preview.date, NXFormat.dayOffset(date, now: now) != 0 else { return }
            chips.append(day(date))
            showsDay = true
        }
        for (index, mark) in marks.enumerated() {
            let id = "\(index)-\(mark.kind.rawValue)-\(mark.raw.lowercased())"
            switch mark.kind {
            case .date:
                guard !showsDay, let date = preview.date else { continue }
                var chip = day(date)
                chip.raw = mark.raw
                chips.append(chip)
                showsDay = true
            case .time:
                guard !showsTime, preview.includesTime, let date = preview.date else { continue }
                impliedDay()
                chips.append(CaptureChip(id: "time", kind: .time, label: NXFormat.clock(date), raw: mark.raw))
                showsTime = true
            case .repeatRule:
                guard !showsRepeat, preview.recurrence != nil else { continue }
                impliedDay()
                chips.append(CaptureChip(id: "repeat", kind: .repeatRule, label: mark.raw, raw: mark.raw))
                showsRepeat = true
            case .label:
                chips.append(CaptureChip(id: id, kind: .label, label: String(mark.raw.dropFirst()), raw: mark.raw))
            case .priority:
                // The first one, which is the one Return saves.
                guard !showsPriority, let priority else { continue }
                chips.append(CaptureChip(id: "priority", kind: .priority(priority), label: priority.title, raw: mark.raw))
                showsPriority = true
            case .estimate:
                chips.append(CaptureChip(id: id, kind: .estimate, label: "\(mark.raw.dropFirst()) estimate", raw: mark.raw))
            case .list:
                chips.append(CaptureChip(id: "list", kind: .list, label: listName ?? String(mark.raw.dropFirst()), raw: mark.raw))
            }
        }
        if forToday, !showsDay, let date = preview.date, NXFormat.dayOffset(date, now: now) == 0 {
            chips.insert(CaptureChip(id: "date-Today", kind: .day, label: "Today", typed: false), at: 0)
        }
        return chips
    }
}

/// One of the capture card's chips: what it says and what it stands for,
/// which gives it its icon and tone.
struct CaptureChip: Equatable {
    enum Kind: Equatable { case day, time, repeatRule, label, priority(TaskPriority), estimate, list }
    let id: String
    let kind: Kind
    let label: String
    /// Whether what was typed brings it, so it pops in as the design's typed
    /// chips do. The Today a capture for today leads with is simply there.
    var typed = true
    /// The words typed for it, which "Keep as text" hands back to the title;
    /// nil for a chip nothing typed brought, like Today or an implied day.
    var raw: String?
}
