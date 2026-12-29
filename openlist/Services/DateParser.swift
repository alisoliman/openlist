//
//  DateParser.swift
//  openlist
//

import Foundation

/// The result of scanning free text for scheduling information.
struct ParsedSchedule: Equatable {
    var date: Date?
    var includesTime: Bool = false
    var recurrence: Recurrence?
    /// A picked day may move "every week", but never "every Monday".
    var inferredWeekday = false
    /// Ranges of the input that were consumed, so a caller can take exactly
    /// those spans out of the text it holds.
    var consumedRanges: [NSRange] = []
    /// What each of `consumedRanges` was read as, in the same order, so a
    /// caller can mark up the repeat rule, day and time it found.
    var consumedParts: [Part] = []
    /// "someday": no day, on purpose. `date` is nil.
    var isSomeday = false
    /// "tonight": the evening of `date`, today.
    var isEvening = false

    enum Part: Equatable { case recurrence, day, time }

    var isEmpty: Bool { date == nil && recurrence == nil && !isSomeday }

    /// Panel input may contain joiners, but never leftover title text.
    func covers(_ text: String) -> Bool {
        let rest = NSMutableString(string: text)
        for range in consumedRanges.sorted(by: { $0.location > $1.location }) {
            rest.replaceCharacters(in: range, with: " ")
        }
        return (rest as String).lowercased().split(whereSeparator: \.isWhitespace)
            .allSatisfy { ["on", "at", "by", "the"].contains($0) }
    }

    /// What it plans the task for, as the store's `setWhen` takes it; nil
    /// when it names no day (or names only a repeat rule's).
    var when: TaskWhen? {
        if isSomeday { return .someday }
        guard let date else { return nil }
        return TaskWhen(date: date, includesTime: includesTime, isEvening: isEvening)
    }
}

/// Recognises natural-language dates, times and repeat rules inside task text.
///
/// In "call mum tomorrow at 6pm" it finds a due date and time and reports
/// where the phrases are (`consumedRanges`, `consumedParts`); callers such as
/// `CaptureParse` mark them up and take them out of the title. Matching is
/// deliberately conservative: only unambiguous phrases are consumed so
/// ordinary prose such as "may" or "march" survives untouched.
enum DateParser {
    static func parse(_ text: String, reference: Date = .now, calendar: Calendar = .current) -> ParsedSchedule {
        let ns = text as NSString
        var consumed: [NSRange] = []

        // "someday" plans no day at all, so nothing else is read as one.
        if let range = firstMatch(pattern: "\\bsome\\s?day\\b", in: ns, avoiding: consumed) {
            return ParsedSchedule(consumedRanges: [range], consumedParts: [.day], isSomeday: true)
        }

        var repeatHour: Int?
        var recurrence = matchRecurrence(in: ns, consumed: &consumed, hour: &repeatHour)
        let consumedByRecurrence = consumed.count
        let explicit = matchDay(in: ns, reference: reference, calendar: calendar, consumed: &consumed)
        let consumedByDay = consumed.count
        var day = explicit?.date
        let evening = explicit?.isEvening == true || (repeatHour ?? 0) > 12
        let time = explicit?.includesTime == true ? nil
            : matchTime(in: ns, evening: evening, consumed: &consumed) ?? repeatHour.map { TimeOfDay(hour: $0, minute: 0) }

        // A repeat rule that names weekdays, with no explicit day, starts on
        // the first day it matches, time included: "every monday" typed on a
        // Saturday means next Monday, and "every monday 9am" typed on a Monday
        // after nine means the Monday after.
        let today = calendar.startOfDay(for: reference)
        var startsOnRuleDay = false
        if day == nil, let recurrence, recurrence.frequency == .weekly, !recurrence.weekdays.isEmpty {
            var first = firstMatchingDay(from: today, weekdays: recurrence.weekdays, calendar: calendar)
            if let time, let start = combine(day: first, time: time, reference: reference, hadExplicitDay: true, calendar: calendar),
               start < reference, let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) {
                first = firstMatchingDay(from: tomorrow, weekdays: recurrence.weekdays, calendar: calendar)
            }
            day = first
            startsOnRuleDay = true
        }
        if day == nil, time != nil || recurrence != nil { day = today }
        if let time, let base = day {
            day = combine(day: base, time: time, reference: reference,
                          hadExplicitDay: startsOnRuleDay || explicit != nil, calendar: calendar)
        }

        let inferredWeekday = recurrence?.frequency == .weekly && recurrence?.weekdays.isEmpty == true
        if inferredWeekday, let day {
            recurrence?.weekdays = [calendar.component(.weekday, from: day)]
        }

        return ParsedSchedule(
            date: day,
            includesTime: explicit?.includesTime == true || time != nil,
            recurrence: recurrence,
            inferredWeekday: inferredWeekday,
            consumedRanges: consumed,
            consumedParts: consumed.indices.map {
                $0 < consumedByRecurrence ? .recurrence : $0 < consumedByDay ? .day : .time
            },
            isEvening: explicit?.isEvening == true
        )
    }

    // MARK: - The date panel's type box

    /// Reads what's typed in the date panel's box ("Type a date or time"),
    /// the whole of it, as the design's panel does: `fri 3pm`, `3pm` (today),
    /// `15:00`, `9am`, `12am`, `tomorrow` or `tom`, `tonight` or `evening`,
    /// `someday`, `next week`, a weekday (`fri`, `friday`, `next friday`),
    /// and any other phrase `parse` reads whole ("25 dec", "in 3 days").
    /// Words being typed count as soon as they're unambiguous: `tod`, `tom`,
    /// `some`, `toni`, `eve`, `next w`, `thu`. `no date`, `none` or `clear`
    /// is no day at all. Nil when it isn't understood, so the panel shows
    /// nothing to apply.
    static func parseWhen(_ text: String, reference: Date = .now, calendar: Calendar = .current) -> TaskWhen? {
        var words = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        guard !words.isEmpty else { return nil }
        // The typed equivalents of Clear Date and Clear Deadline.
        if ["no date", "none", "clear"].contains(words) { return .unscheduled }
        let today = calendar.startOfDay(for: reference)

        // Keep the panel's partial-day vocabulary ("tom 3pm") and its
        // same-day interpretation of a bare clock, even after that hour.
        let fullPhrase = words
        var clock: Clock?
        if let match = cache.regex(for: "(?:^|\\s)\(clockPattern)$")?.firstMatch(in: words, range: NSRange(words.startIndex..., in: words)),
           let whole = Range(match.range, in: words) {
            guard let value = Clock(match, in: words as NSString) else { return nil }
            clock = value
            words = String(words[..<whole.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        func on(_ day: Date, evening: Bool = false) -> TaskWhen {
            if let time = clock?.time(inEvening: evening) {
                let when = TaskWhen.day(day, hour: time.hour, minute: time.minute, calendar: calendar)
                return evening ? TaskWhen(date: when.date, includesTime: true, isEvening: true) : when
            }
            return evening ? .evening(of: day, calendar: calendar) : .day(day, calendar: calendar)
        }
        func later(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: today) ?? today }

        // A day with "evening" or "night" after it is that day's evening.
        var evening = false
        for suffix in [" evening", " eve", " night"] where words.hasSuffix(suffix) && words != "this" + suffix {
            words = String(words.dropLast(suffix.count))
            evening = true
        }
        if words.isEmpty { return on(today, evening: evening) }
        if "today".hasPrefix(words), words.count >= 3 { return on(today, evening: evening) }
        if words.hasPrefix("tom") && "tomorrow".hasPrefix(words) || ["tmr", "tmrw"].contains(words) {
            return on(later(1), evening: evening)
        }
        if words.count >= 4, "someday".hasPrefix(words) || words == "some day" { return .someday }
        if words.count >= 4, "tonight".hasPrefix(words) { return on(today, evening: true) }
        if words.count >= 3, "evening".hasPrefix(words) { return on(today, evening: true) }
        // "next w", or "next wee" on, is next week; "next we" may yet be
        // "next wednesday", and "next wed" is.
        if words == "next w" || words.count >= 8 && "next week".hasPrefix(words) {
            return on(TaskWhen.nextWeekDay(from: reference, calendar: calendar), evening: evening)
        }
        // A weekday as far as it's been typed: "thu", "thurs", "next fri".
        let next = words.hasPrefix("next ")
        let name = next ? String(words.dropFirst(5)) : words
        if name.count >= 3, let weekday = weekdays.first(where: { $0.key.hasPrefix(name) })?.value {
            let target = day(of: weekday, after: today, next: next, calendar: calendar) ?? today
            return on(target, evening: evening)
        }

        // Anything else `parse` reads with nothing left over: "25 dec", "in 3 days".
        let phrase = clock == nil ? words : fullPhrase
        let parsed = parse(phrase, reference: reference, calendar: calendar)
        guard parsed.recurrence == nil, let when = parsed.when, parsed.covers(phrase) else { return nil }
        if evening, let date = when.date {
            return TaskWhen(date: date, includesTime: when.includesTime, isEvening: true)
        }
        return when
    }

    // MARK: - Day phrases

    private struct TimeOfDay: Equatable {
        var hour: Int
        var minute: Int
    }

    private static func matchDay(in ns: NSString, reference: Date, calendar: Calendar, consumed: inout [NSRange]) -> TaskWhen? {
        let today = calendar.startOfDay(for: reference)
        if let match = firstMatchResult(pattern: "\\b(\(weekdayNames))\\s+next\\s+week\\b", in: ns, avoiding: consumed),
           let weekday = weekdays[ns.substring(with: match.range(at: 1)).lowercased()] {
            consumed.append(match.range)
            let monday = TaskWhen.nextWeekDay(from: today, calendar: calendar)
            return .day(firstMatchingDay(from: monday, weekdays: [weekday], calendar: calendar), calendar: calendar)
        }
        if let range = firstMatch(pattern: #"\bthis(?=\s+(?:morning|afternoon|evening|night)\b)"#, in: ns, avoiding: consumed) {
            consumed.append(range)
            return .day(today, calendar: calendar)
        }

        // Relative keywords, longest first so "the day after tomorrow" wins.
        let keywords: [(String, (Date) -> Date?)] = [
            ("the day after tomorrow", { calendar.date(byAdding: .day, value: 2, to: $0) }),
            ("day after tomorrow", { calendar.date(byAdding: .day, value: 2, to: $0) }),
            ("next weekend", { nextWeekend(after: $0, calendar: calendar) }),
            ("this weekend", { upcomingWeekend(from: $0, calendar: calendar) }),
            // The coming Monday, or the one after when that's tomorrow (`TaskWhen.nextWeekDay`).
            ("next week", { TaskWhen.nextWeekDay(from: $0, calendar: calendar) }),
            ("next month", { calendar.date(byAdding: .month, value: 1, to: $0) }),
            ("next year", { calendar.date(byAdding: .year, value: 1, to: $0) }),
            ("end of week", { firstMatchingDay(from: $0, weekdays: [6], calendar: calendar) }),
            ("end of month", { endOfMonth(from: $0, calendar: calendar) }),
            ("tomorrow", { calendar.date(byAdding: .day, value: 1, to: $0) }),
            ("tmrw", { calendar.date(byAdding: .day, value: 1, to: $0) }),
            ("tmr", { calendar.date(byAdding: .day, value: 1, to: $0) }),
            ("yesterday", { calendar.date(byAdding: .day, value: -1, to: $0) }),
            ("today", { $0 }),
            // A day with no time of its own: due today, like the design's capture.
            ("tonight", { $0 }),
        ]

        for (phrase, transform) in keywords {
            if let range = firstMatch(pattern: "\\b\(NSRegularExpression.escapedPattern(for: phrase))\\b", in: ns, avoiding: consumed) {
                consumed.append(range)
                guard let date = transform(today) else { return nil }
                return TaskWhen(date: date, isEvening: phrase == "tonight")
            }
        }

        // "in 3 days", "in two weeks"
        if let (range, value, unit) = matchRelativeOffset(in: ns, avoiding: consumed) {
            let timed = unit == .hour || unit == .minute
            guard let date = calendar.date(byAdding: unit, value: value, to: timed ? reference : today) else { return nil }
            consumed.append(range)
            return TaskWhen(date: date, includesTime: timed)
        }

        // Match the calendar date before the weekday in "Fri, 25 Dec".
        if let date = matchExplicitDate(in: ns, reference: reference, calendar: calendar, consumed: &consumed) {
            return .day(date, calendar: calendar)
        }
        guard let (range, weekday, qualifier) = matchWeekday(in: ns, avoiding: consumed) else { return nil }
        consumed.append(range)
        if qualifier == "this" {
            return .day(firstMatchingDay(from: today, weekdays: [weekday], calendar: calendar), calendar: calendar)
        }
        return TaskWhen(date: day(of: weekday, after: today, next: qualifier == "next", calendar: calendar))
    }

    private static func matchRelativeOffset(
        in ns: NSString,
        avoiding consumed: [NSRange]
    ) -> (NSRange, Int, Calendar.Component)? {
        let pattern = "\\bin\\s+(\\d+|\(numberNames))\\s+(minute|min|hour|hr|day|week|month|year)s?\\b"
        guard let match = firstMatchResult(pattern: pattern, in: ns, avoiding: consumed) else { return nil }

        let amountText = ns.substring(with: match.range(at: 1)).lowercased()
        let unitText = ns.substring(with: match.range(at: 2)).lowercased()
        guard let amount = Int(amountText) ?? smallNumbers[amountText] else { return nil }

        let component: Calendar.Component
        switch unitText {
        case "minute", "min": component = .minute
        case "hour", "hr": component = .hour
        case "day": component = .day
        case "week": component = .weekOfYear
        case "month": component = .month
        default: component = .year
        }
        return (match.range, amount, component)
    }

    private static func matchWeekday(
        in ns: NSString,
        avoiding consumed: [NSRange]
    ) -> (NSRange, Int, String)? {
        let pattern = "\\b(?:(next|this|on|coming)\\s+)?(\(weekdayNames))\\b"
        guard let match = firstMatchResult(pattern: pattern, in: ns, avoiding: consumed) else { return nil }

        let qualifier = match.range(at: 1).location == NSNotFound
            ? ""
            : ns.substring(with: match.range(at: 1)).lowercased()
        let name = ns.substring(with: match.range(at: 2)).lowercased()
        guard let weekday = weekdays[name] else { return nil }
        return (match.range, weekday, qualifier)
    }

    /// A weekday means its next occurrence after today, a week on when it is
    /// today's ("sat" on a Saturday is next Saturday, never today), and with
    /// "next" a week after that ("next fri" on Saturday 5 is Friday 18).
    /// "next <today's weekday>" is a week on, as the bare one is.
    static func day(of weekday: Int, after today: Date, next: Bool, calendar: Calendar = .current) -> Date? {
        let delta = (weekday - calendar.component(.weekday, from: today) + 7) % 7
        let days = next ? (delta == 0 ? 7 : delta + 7) : (delta == 0 ? 7 : delta)
        return calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: today))
    }

    private static func matchExplicitDate(
        in ns: NSString,
        reference: Date,
        calendar: Calendar,
        consumed: inout [NSRange]
    ) -> Date? {
        let prefix = "\\b(?:(?:\(weekdayNames)),?\\s+(?:the\\s+)?)?"
        let day = "(\\d{1,2})(?:st|nd|rd|th)?"
        let month = "(\(monthNames))\\.?"
        let year = "(?:,?\\s+(\\d{4}))?\\b"

        // ISO and both "25 December" and "December 25" use the same
        // validation. Calendar.date(from:) alone rolls 31 June into July.
        for (pattern, d, m, y) in [
            ("(\\d{4})-(\\d{1,2})-(\\d{1,2})\\b", 3, 2, 1),
            ("\(day)\\s+\(month)\(year)", 1, 2, 3),
            ("\(month)\\s+\(day)\(year)", 2, 1, 3)
        ] {
            guard let match = firstMatchResult(pattern: prefix + pattern, in: ns, avoiding: consumed) else { continue }
            let monthText = ns.substring(with: match.range(at: m)).lowercased()
            let year = match.range(at: y).location == NSNotFound ? nil : Int(ns.substring(with: match.range(at: y)))
            if let date = resolveDate(day: Int(ns.substring(with: match.range(at: d))), month: months[monthText] ?? Int(monthText),
                                      year: year, reference: reference, calendar: calendar) {
                consumed.append(match.range)
                return date
            }
        }

        // Numeric: 25/12 or 12/25/2026, interpreted using the user's locale order.
        // Only "/" is treated as a separator — a dot is far more often a
        // decimal point ("upgrade to swift 6.2", "buy 2.5 kg flour").
        if let match = firstMatchResult(pattern: prefix + #"(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b"#, in: ns, avoiding: consumed) {
            let first = Int(ns.substring(with: match.range(at: 1)))
            let second = Int(ns.substring(with: match.range(at: 2)))
            var year: Int?
            if match.range(at: 3).location != NSNotFound {
                let raw = Int(ns.substring(with: match.range(at: 3))) ?? 0
                year = raw < 100 ? 2_000 + raw : raw
            }

            if year == nil {
                let tail = ns.substring(from: NSMaxRange(match.range))
                let lead = ns.substring(to: match.range.location)
                let cue = lead.range(of: #"\b(?:on|by|due)\s+$"#, options: [.regularExpression, .caseInsensitive])
                if first == 24, second == 7, ns.length != match.range.length, cue == nil { return nil }
                if tail.range(of: #"^\s*(?:cups?|teaspoons?|tablespoons?|tsp|tbsp|oz|lbs?|kg|g|ml|litres?|liters?|inch(?:es)?|miles?)\b"#,
                              options: [.regularExpression, .caseInsensitive]) != nil { return nil }
            }
            let monthFirst = localePrefersMonthFirst(calendar.locale ?? .current)
            var day = monthFirst ? second : first
            var month = monthFirst ? first : second
            // Fall back to the other reading when the preferred one is impossible.
            if (month ?? 0) > 12, (day ?? 0) <= 12 { swap(&day, &month) }

            if let date = resolveDate(day: day, month: month, year: year, reference: reference, calendar: calendar) {
                consumed.append(match.range)
                return date
            }
        }

        return nil
    }

    // MARK: - Time phrases

    // Require a cue, a colon or am/pm. A plain number such as the 25
    // in "Dec 25" never counts as a clock.
    private static let clockPattern = #"(?:\bat\s+|@\s*|\b(?=\d{1,2}(?::\d{2}|\s*[ap]\.?m\b)))\b(\d{1,2})(?::(\d{2}))?(?:\s*([ap])\.?m\.?)?(?!\w|:\d)"#

    private struct Clock {
        let hour: Int
        let minute: Int
        let ambiguous: Bool

        init?(_ match: NSTextCheckingResult, in ns: NSString) {
            let digits = ns.substring(with: match.range(at: 1))
            guard var hour = Int(digits), hour < 24 else { return nil }
            if match.range(at: 2).location == NSNotFound {
                minute = 0
            } else {
                guard let value = Int(ns.substring(with: match.range(at: 2))), value < 60 else { return nil }
                minute = value
            }
            if match.range(at: 3).location != NSNotFound {
                guard (1...12).contains(hour) else { return nil }
                hour = hour % 12 + (ns.substring(with: match.range(at: 3)).lowercased() == "p" ? 12 : 0)
                ambiguous = false
            } else {
                ambiguous = !digits.hasPrefix("0") && (1...11).contains(hour)
            }
            self.hour = hour
        }

        func time(inEvening: Bool) -> TimeOfDay {
            TimeOfDay(hour: hour + (inEvening && ambiguous ? 12 : 0), minute: minute)
        }
    }

    private static let namedHours = ["midnight": 0, "noon": 12, "midday": 12, "morning": 9,
                                     "afternoon": 14, "evening": 18, "night": 20]

    private static func matchTime(in ns: NSString, evening: Bool, consumed: inout [NSRange]) -> TimeOfDay? {
        let clockMatch = firstMatchResult(pattern: clockPattern, in: ns, avoiding: consumed)
        let clock = clockMatch.flatMap { Clock($0, in: ns) }
        let named = firstMatchResult(pattern: #"\b(?:in\s+the\s+)?(morning|afternoon|evening|night|midnight|noon|midday)\b"#,
                                     in: ns, avoiding: consumed)
        var namedHour: Int?
        if let named {
            // With an explicit clock only take a modifier connected to the
            // schedule. Leave "morning briefing tomorrow at 3pm" intact.
            func adjacent(_ range: NSRange) -> Bool {
                let (first, last) = range.location < named.range.location ? (range, named.range) : (named.range, range)
                let gap = NSRange(location: NSMaxRange(first), length: last.location - NSMaxRange(first))
                return ns.substring(with: gap).trimmingCharacters(in: .whitespaces).isEmpty
            }
            if clock == nil || clockMatch.map({ adjacent($0.range) }) == true || consumed.contains(where: adjacent) {
                namedHour = namedHours[ns.substring(with: named.range(at: 1)).lowercased()]
                consumed.append(named.range)
            }
        }
        if let clock, let clockMatch {
            consumed.append(clockMatch.range)
            return clock.time(inEvening: evening || (namedHour ?? 0) > 12)
        }
        return namedHour.map { TimeOfDay(hour: $0, minute: 0) }
    }

    // MARK: - Repeat phrases

    private static func matchRecurrence(in ns: NSString, consumed: inout [NSRange], hour: inout Int?) -> Recurrence? {
        // Keep the entire repeat as one editable token. Picking a date
        // must not leave just "every" in the title.
        if let match = firstMatchResult(pattern: #"\bevery\s+(morning|afternoon|evening|night)\b"#, in: ns, avoiding: consumed) {
            hour = namedHours[ns.substring(with: match.range(at: 1)).lowercased()]
            consumed.append(match.range)
            return .daily
        }

        // "every weekday" / "every weekend"
        if let range = firstMatch(pattern: "\\bevery\\s+weekday(?:s)?\\b", in: ns, avoiding: consumed) {
            consumed.append(range)
            return .weekdaysOnly
        }
        if let range = firstMatch(pattern: "\\bevery\\s+weekend(?:s)?\\b", in: ns, avoiding: consumed) {
            consumed.append(range)
            return Recurrence(frequency: .weekly, interval: 1, weekdays: [1, 7])
        }

        // Match and extract with the same vocabulary, including the
        // optional final comma in "every Mon, Wed, and Fri".
        let separator = #"\s*(?:,\s*(?:and\s+)?|&|\band\b)\s*"#
        let list = "\\bevery\\s+(other\\s+)?((?:\(weekdayNames))\\b(?:\(separator)(?:\(weekdayNames))\\b)*)"
        if let match = firstMatchResult(pattern: list, in: ns, avoiding: consumed) {
            let days = ns.substring(with: match.range(at: 2)).lowercased()
                .split(whereSeparator: { !$0.isLetter }).compactMap { weekdays[String($0)] }
            consumed.append(match.range)
            return Recurrence(frequency: .weekly, interval: match.range(at: 1).location == NSNotFound ? 1 : 2, weekdays: Set(days))
        }

        // "every 2 weeks", "every other day", "every day"
        if let match = firstMatchResult(
            pattern: "\\bevery\\s+(other\\s+|\\d+\\s+|a\\s+|an\\s+)?(day|week|month|year|fortnight)s?\\b",
            in: ns,
            avoiding: consumed
        ) {
            let qualifier = match.range(at: 1).location == NSNotFound
                ? ""
                : ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces).lowercased()
            let unit = ns.substring(with: match.range(at: 2)).lowercased()

            var interval = 1
            if qualifier == "other" { interval = 2 }
            else if let value = Int(qualifier), value > 0 { interval = value }

            let frequency: Recurrence.Frequency
            switch unit {
            case "day": frequency = .daily
            case "week": frequency = .weekly
            case "fortnight":
                guard interval <= Int.max / 2 else { return nil }
                frequency = .weekly
                interval *= 2
            case "month": frequency = .monthly
            default: frequency = .yearly
            }

            consumed.append(match.range)
            return Recurrence(frequency: frequency, interval: interval)
        }

        let adverbs: [(String, Recurrence)] = [
            ("daily", .daily),
            ("weekly", .weekly),
            ("biweekly", Recurrence(frequency: .weekly, interval: 2)),
            ("fortnightly", Recurrence(frequency: .weekly, interval: 2)),
            ("monthly", .monthly),
            ("quarterly", Recurrence(frequency: .monthly, interval: 3)),
            ("yearly", .yearly),
            ("annually", .yearly),
        ]
        // After an article or possessive the word names a kind of thing,
        // not how often: "the quarterly report", "my weekly review".
        let determiner = "(?<!\\b(?:the|a|an|my|our|your|his|her|their|this|that|next|last|each)\\s)"
        for (word, rule) in adverbs {
            if let range = firstMatch(pattern: "\(determiner)\\b\(word)\\b", in: ns, avoiding: consumed) {
                consumed.append(range)
                return rule
            }
        }

        return nil
    }

    // MARK: - Assembly helpers

    private static func combine(day: Date, time: TimeOfDay, reference: Date, hadExplicitDay: Bool, calendar: Calendar) -> Date? {
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = time.hour
        components.minute = time.minute
        guard let candidate = calendar.date(from: components) else { return nil }

        // A bare time that has already passed today rolls to tomorrow.
        if !hadExplicitDay, candidate < reference, calendar.isDate(day, inSameDayAs: reference) {
            return calendar.date(byAdding: .day, value: 1, to: candidate)
        }
        return candidate
    }

    private static func resolveDate(day: Int?, month: Int?, year: Int?, reference: Date, calendar: Calendar) -> Date? {
        guard let day, let month, day >= 1, day <= 31, month >= 1, month <= 12 else { return nil }
        let today = calendar.startOfDay(for: reference)
        let start = year ?? calendar.component(.year, from: today)
        // A yearless leap day can be several years away.
        let last = year == nil ? start + (month == 2 && day == 29 ? 8 : 1) : start
        for candidate in start...last {
            let parts = DateComponents(year: candidate, month: month, day: day)
            if parts.isValidDate(in: calendar), let date = calendar.date(from: parts), year != nil || date >= today {
                return date
            }
        }
        return nil
    }

    /// The soonest day on or after `start` whose weekday is in `weekdays`.
    private static func firstMatchingDay(from start: Date, weekdays: Set<Int>, calendar: Calendar) -> Date {
        for offset in 0..<7 {
            guard let candidate = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            if weekdays.contains(calendar.component(.weekday, from: candidate)) { return candidate }
        }
        return start
    }

    private static func upcomingWeekend(from date: Date, calendar: Calendar) -> Date? {
        let weekday = calendar.component(.weekday, from: date)
        // During the weekend, "this weekend" still includes today.
        if weekday == 7 || weekday == 1 { return date }
        return firstMatchingDay(from: date, weekdays: [7], calendar: calendar)
    }

    private static func nextWeekend(after date: Date, calendar: Calendar) -> Date? {
        if calendar.component(.weekday, from: date) == 1 {
            return firstMatchingDay(from: date, weekdays: [7], calendar: calendar)
        }
        guard let thisWeekend = upcomingWeekend(from: date, calendar: calendar) else { return nil }
        return calendar.date(byAdding: .day, value: 7, to: thisWeekend)
    }

    private static func endOfMonth(from date: Date, calendar: Calendar) -> Date? {
        guard let interval = calendar.dateInterval(of: .month, for: date) else { return nil }
        return calendar.date(byAdding: .day, value: -1, to: interval.end)
    }

    // MARK: - Lexicon

    private static let weekdays = [
        "sunday": 1, "sun": 1, "monday": 2, "mon": 2, "tuesday": 3, "tue": 3, "tues": 3,
        "wednesday": 4, "wed": 4, "thursday": 5, "thu": 5, "thur": 5, "thurs": 5,
        "friday": 6, "fri": 6, "saturday": 7, "sat": 7
    ]
    private static let months = [
        "january": 1, "jan": 1, "february": 2, "feb": 2, "march": 3, "mar": 3, "april": 4, "apr": 4,
        "may": 5, "june": 6, "jun": 6, "july": 7, "jul": 7, "august": 8, "aug": 8,
        "september": 9, "sep": 9, "sept": 9, "october": 10, "oct": 10, "november": 11, "nov": 11,
        "december": 12, "dec": 12
    ]
    static let smallNumbers = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
        "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20,
        "thirty": 30, "forty": 40, "forty five": 45, "forty-five": 45, "fifty": 50, "sixty": 60, "ninety": 90
    ]
    static let weekdayNames = weekdays.keys.sorted(by: >).joined(separator: "|")
    static let numberNames = smallNumbers.keys.sorted(by: >).joined(separator: "|")
    static let monthNames = months.keys.sorted(by: >).joined(separator: "|")

    private static func localePrefersMonthFirst(_ locale: Locale) -> Bool {
        let template = DateFormatter.dateFormat(fromTemplate: "yMd", options: 0, locale: locale) ?? "M/d/y"
        guard let month = template.firstIndex(where: { $0 == "M" }),
              let day = template.firstIndex(where: { $0 == "d" }) else { return true }
        return month < day
    }

    // MARK: - Regex plumbing

    private static let cache = RegexCache(options: [.caseInsensitive])

    private static func firstMatch(pattern: String, in ns: NSString, avoiding consumed: [NSRange]) -> NSRange? {
        firstMatchResult(pattern: pattern, in: ns, avoiding: consumed)?.range
    }

    private static func firstMatchResult(
        pattern: String,
        in ns: NSString,
        avoiding consumed: [NSRange]
    ) -> NSTextCheckingResult? {
        guard let regex = cache.regex(for: pattern) else { return nil }
        let full = NSRange(location: 0, length: ns.length)
        for match in regex.matches(in: ns as String, options: [], range: full) {
            if consumed.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) { continue }
            return match
        }
        return nil
    }
}
