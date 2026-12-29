// Headless checks for the pure-logic layer: natural-language date parsing,
// the recurrence engine, when the change log's writes reached saved
// history and how saved history reads as changes. Compiled and run by
// Tools/run-logic-checks.sh.

import Foundation

var failures = 0
var checks = 0

@MainActor
func check(_ condition: Bool, _ label: String, _ detail: @autoclosure () -> String = "") {
    checks += 1
    if !condition {
        failures += 1
        let extra = detail()
        print("FAIL  \(label)\(extra.isEmpty ? "" : " — \(extra)")")
    }
}

let calendar = Calendar.current
// A fixed reference so results never depend on when the checks run:
// Wednesday 3 June 2026, 10:00 local time.
var referenceComponents = DateComponents()
referenceComponents.year = 2026
referenceComponents.month = 6
referenceComponents.day = 3
referenceComponents.hour = 10
let reference = calendar.date(from: referenceComponents)!

func day(_ date: Date?) -> DateComponents? {
    guard let date else { return nil }
    return calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
}

func describe(_ date: Date?) -> String {
    guard let date else { return "nil" }
    return date.formatted(date: .abbreviated, time: .shortened)
}

/// The phrases the parser consumed from `text`, in reading order, which a
/// caller such as `CaptureParse` takes out of the title.
func consumed(_ parsed: ParsedSchedule, in text: String) -> [String] {
    let ns = text as NSString
    return parsed.consumedRanges.sorted { $0.location < $1.location }.map {
        ns.substring(with: $0).trimmingCharacters(in: .whitespaces)
    }
}

// Weekend presets and free-text capture must agree, including both days
// of the current weekend rather than silently deferring a week.
do {
    for (referenceDay, expectedThis, expectedNext) in [(3, 6, 13), (6, 6, 13), (7, 7, 13)] {
        let current = calendar.date(bySetting: .day, value: referenceDay, of: reference)!
        let thisWeekend = DateParser.parse("plan this weekend", reference: current)
        let nextWeekend = DateParser.parse("plan next weekend", reference: current)
        check(day(thisWeekend.date)?.day == expectedThis,
              "this weekend from June \(referenceDay) resolves June \(expectedThis)", describe(thisWeekend.date))
        check(day(nextWeekend.date)?.day == expectedNext,
              "next weekend from June \(referenceDay) resolves June \(expectedNext)", describe(nextWeekend.date))
    }
}

// MARK: - DateParser

do {
    let parsed = DateParser.parse("buy milk tomorrow", reference: reference)
    let d = day(parsed.date)
    check(d?.day == 4 && d?.month == 6, "tomorrow resolves to the next day", describe(parsed.date))
    check(consumed(parsed, in: "buy milk tomorrow") == ["tomorrow"], "tomorrow is consumed", "\(consumed(parsed, in: "buy milk tomorrow"))")
    check(!parsed.includesTime, "bare day has no time")
}

do {
    let parsed = DateParser.parse("call mum tomorrow at 6pm", reference: reference)
    let d = day(parsed.date)
    check(d?.day == 4 && d?.hour == 18, "tomorrow at 6pm", describe(parsed.date))
    check(parsed.includesTime, "time flag set")
    check(consumed(parsed, in: "call mum tomorrow at 6pm") == ["tomorrow", "at 6pm"], "phrase consumed",
          "\(consumed(parsed, in: "call mum tomorrow at 6pm"))")
}

do {
    let parsed = DateParser.parse("standup at 9:30am", reference: reference)
    let d = day(parsed.date)
    check(d?.hour == 9 && d?.minute == 30, "9:30am parsed", describe(parsed.date))
    check(consumed(parsed, in: "standup at 9:30am") == ["at 9:30am"], "time consumed", "\(consumed(parsed, in: "standup at 9:30am"))")
}

do {
    // 08:00 has already passed at the 10:00 reference, so it rolls to tomorrow.
    let parsed = DateParser.parse("gym at 8am", reference: reference)
    let d = day(parsed.date)
    check(d?.day == 4 && d?.hour == 8, "past bare time rolls to tomorrow", describe(parsed.date))
}

do {
    let parsed = DateParser.parse("pay rent in 3 days", reference: reference)
    let d = day(parsed.date)
    check(d?.day == 6, "in 3 days", describe(parsed.date))
    check(consumed(parsed, in: "pay rent in 3 days") == ["in 3 days"], "offset consumed", "\(consumed(parsed, in: "pay rent in 3 days"))")
}

do {
    // Wednesday → next Friday is the 5th.
    let parsed = DateParser.parse("submit report on friday", reference: reference)
    let d = day(parsed.date)
    check(d?.day == 5, "upcoming friday", describe(parsed.date))
    check(consumed(parsed, in: "submit report on friday") == ["on friday"], "on + weekday consumed",
          "\(consumed(parsed, in: "submit report on friday"))")
}

do {
    // "next monday" is the Monday after the coming one, as the date
    // panel reads it (OneClickDate's parse()).
    let parsed = DateParser.parse("review next monday", reference: reference)
    let d = day(parsed.date)
    check(d?.day == 15, "next monday", describe(parsed.date))
}

do {
    let parsed = DateParser.parse("dentist 25 december", reference: reference)
    let d = day(parsed.date)
    check(d?.day == 25 && d?.month == 12, "day + month name", describe(parsed.date))
}

do {
    let parsed = DateParser.parse("launch 2026-11-05", reference: reference)
    let d = day(parsed.date)
    check(d?.year == 2026 && d?.month == 11 && d?.day == 5, "ISO date", describe(parsed.date))
}

do {
    let parsed = DateParser.parse("water plants every 2 days", reference: reference)
    check(parsed.recurrence?.frequency == .daily, "every 2 days → daily")
    check(parsed.recurrence?.interval == 2, "interval 2")
    check(consumed(parsed, in: "water plants every 2 days") == ["every 2 days"], "rule consumed",
          "\(consumed(parsed, in: "water plants every 2 days"))")
}

do {
    let parsed = DateParser.parse("team sync every monday", reference: reference)
    check(parsed.recurrence?.frequency == .weekly, "every monday → weekly")
    check(parsed.recurrence?.weekdays == [2], "monday captured", "\(parsed.recurrence?.weekdays ?? [])")
}

do {
    let parsed = DateParser.parse("standup every weekday", reference: reference)
    check(parsed.recurrence?.weekdays == [2, 3, 4, 5, 6], "weekdays only")
}

do {
    let parsed = DateParser.parse("invoices monthly", reference: reference)
    check(parsed.recurrence?.frequency == .monthly, "monthly adverb")
    let named = DateParser.parse("finish the quarterly report", reference: reference)
    check(named.recurrence == nil && named.date == nil, "a frequency word after an article names the thing")
    check(DateParser.parse("prep my weekly review", reference: reference).isEmpty, "…or after a possessive")
}

do {
    // Ordinary prose must survive untouched.
    let parsed = DateParser.parse("email marching band about may flowers", reference: reference)
    check(parsed.date == nil, "no false positive on prose", describe(parsed.date))
    check(parsed.recurrence == nil, "no false recurrence")
}

do {
    let parsed = DateParser.parse("plain task with no date", reference: reference)
    check(parsed.isEmpty, "nothing matched")
    check(parsed.consumedRanges.isEmpty, "text untouched")
}

// MARK: - RecurrenceEngine

func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9) -> Date {
    var c = DateComponents()
    c.year = y; c.month = m; c.day = d; c.hour = h
    return calendar.date(from: c)!
}

do {
    let rule = Recurrence(frequency: .daily, interval: 1)
    let next = RecurrenceEngine.nextDate(rule: rule, dueDate: date(2026, 6, 3), completedAt: date(2026, 6, 3, 11))
    check(day(next)?.day == 4, "daily advances one day", describe(next))
}

do {
    let rule = Recurrence(frequency: .weekly, interval: 1, weekdays: [2])
    // From Wednesday 3 June, the next Monday is the 8th.
    let next = RecurrenceEngine.nextDate(rule: rule, dueDate: date(2026, 6, 3), completedAt: date(2026, 6, 3, 11))
    check(day(next)?.day == 8, "weekly-on-monday finds next monday", describe(next))
}

do {
    let rule = Recurrence(frequency: .weekly, interval: 1, weekdays: [2, 4, 6])
    let next = RecurrenceEngine.nextDate(rule: rule, dueDate: date(2026, 6, 3), completedAt: date(2026, 6, 3, 11))
    // Wednesday is in the set, so the next hit is Friday the 5th.
    check(day(next)?.day == 5, "multi-weekday picks the nearest next", describe(next))
}

do {
    let rule = Recurrence(frequency: .monthly, interval: 1)
    let next = RecurrenceEngine.nextDate(rule: rule, dueDate: date(2026, 1, 31), completedAt: date(2026, 1, 31, 11))
    // Adding a month to 31 January must not overflow into March.
    check(day(next)?.month == 2, "monthly from the 31st stays in February", describe(next))
}

do {
    // A schedule-anchored rule that has fallen weeks behind catches up to the future.
    let rule = Recurrence(frequency: .weekly, interval: 1)
    let next = RecurrenceEngine.nextDate(
        rule: rule,
        dueDate: date(2026, 4, 1),
        completedAt: date(2026, 6, 3, 11)
    )
    check(next != nil && next! > date(2026, 6, 3, 11), "overdue repeat catches up", describe(next))
}

do {
    // Completion-anchored rules measure from when the task was ticked off.
    var rule = Recurrence(frequency: .daily, interval: 7)
    rule.anchor = .completionDate
    let next = RecurrenceEngine.nextDate(
        rule: rule,
        dueDate: date(2026, 4, 1),
        completedAt: date(2026, 6, 3, 11)
    )
    check(day(next)?.month == 6 && day(next)?.day == 10, "completion anchor uses tick-off date", describe(next))
}

do {
    var rule = Recurrence(frequency: .daily, interval: 1)
    rule.endDate = date(2026, 6, 3)
    let next = RecurrenceEngine.nextDate(rule: rule, dueDate: date(2026, 6, 3), completedAt: date(2026, 6, 3, 11))
    check(next == nil, "rule past its end date stops", describe(next))
}

do {
    // Ends › On date keeps the chosen day's occurrences and none after, on a
    // daylight-saving day's 23 or 25 hours too.
    var paris = Calendar(identifier: .gregorian)
    paris.timeZone = TimeZone(identifier: "Europe/Paris")!
    func local(_ m: Int, _ d: Int, _ h: Int = 0, _ minute: Int = 0) -> Date {
        paris.date(from: DateComponents(year: 2026, month: m, day: d, hour: h, minute: minute))!
    }
    for (m, d) in [(3, 29), (10, 25)] {
        let end = Recurrence.endDate(onDay: local(m, d, 12), calendar: paris)
        check(end == local(m, d + 1).addingTimeInterval(-1), "end date is the last second of \(m)/\(d)", "\(end)")
        var rule = Recurrence(frequency: .daily, interval: 1)
        rule.endDate = end
        let onEndDay = RecurrenceEngine.nextDate(rule: rule, dueDate: local(m, d - 1), completedAt: local(m, d - 1, 1), calendar: paris)
        check(onEndDay == local(m, d), "the occurrence on \(m)/\(d), the end day, is kept", "\(String(describing: onEndDay))")
        let lateOnEndDay = RecurrenceEngine.nextDate(rule: rule, dueDate: local(m, d - 1, 23, 30), completedAt: local(m, d - 1, 23, 40), calendar: paris)
        check(lateOnEndDay == local(m, d, 23, 30), "a 23:30 occurrence on \(m)/\(d), the end day, is kept", "\(String(describing: lateOnEndDay))")
        let afterEndDay = RecurrenceEngine.nextDate(rule: rule, dueDate: local(m, d), completedAt: local(m, d, 1), calendar: paris)
        check(afterEndDay == nil, "no occurrence the day after \(m)/\(d), the end day", "\(String(describing: afterEndDay))")
    }
}

do {
    var rule = Recurrence(frequency: .daily, interval: 1)
    rule.occurrenceLimit = 3
    rule.completedOccurrences = 3
    let next = RecurrenceEngine.nextDate(rule: rule, dueDate: date(2026, 6, 3), completedAt: date(2026, 6, 3, 11))
    check(next == nil, "occurrence limit stops the rule", describe(next))
}

do {
    let upcoming = RecurrenceEngine.upcoming(rule: .weekly, from: date(2026, 6, 3), count: 3, now: reference)
    check(upcoming.count == 3, "three previews", "\(upcoming.count)")
    check(day(upcoming.first)?.day == 10, "first preview a week out", describe(upcoming.first))
}

do {
    let past = date(2019, 6, 3)
    check(RecurrenceEngine.upcoming(rule: .daily, from: past, now: reference)
        == [date(2026, 6, 4), date(2026, 6, 5), date(2026, 6, 6)], "daily previews skip years of missed days")
    let fromCompletion = Recurrence(frequency: .weekly, anchor: .completionDate, occurrenceLimit: 2)
    check(RecurrenceEngine.upcoming(rule: fromCompletion, from: past, now: reference) == [date(2026, 6, 10)],
          "a preview counts from completion and stops before exceeding the limit")
    check(RecurrenceEngine.upcoming(rule: fromCompletion, from: date(2026, 8, 1), now: reference) == [date(2026, 8, 8)],
          "a future repeat's preview assumes it will be completed on its due day")
    check(RecurrenceEngine.nextDate(rule: .weekdaysOnly, dueDate: past, completedAt: reference) == date(2026, 6, 4),
          "a weekday rule catches up after more than a thousand occurrences")
}

do {
    let leap = date(2028, 2, 29)
    let dates = RecurrenceEngine.upcoming(rule: .yearly, from: leap, count: 4, now: leap)
    check(dates == [date(2029, 2, 28), date(2030, 2, 28), date(2031, 2, 28), date(2032, 2, 29)],
          "a yearly leap day returns when the month allows it")
    let clamped = RecurrenceEngine.nextOccurrence(rule: .yearly, dueDate: leap, completedAt: leap)!
    let early = date(2029, 2, 27)
    let moved = clamped.rule.keepingSchedule(of: clamped.date)
    check(RecurrenceEngine.nextDate(rule: moved, dueDate: early, completedAt: early) == date(2030, 2, 28),
          "moving a clamped leap day early doesn't repeat the same occurrence")
    var zone = Calendar(identifier: .gregorian)
    zone.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
    func local(_ d: Int, _ h: Int) -> Date {
        zone.date(from: DateComponents(year: 2026, month: 3, day: d, hour: h, minute: 30))!
    }
    let start = local(28, 2)
    check(RecurrenceEngine.upcoming(rule: .daily, from: start, count: 2, now: start, calendar: zone)
        == [local(29, 3), local(30, 2)], "a missing hour changes the one occurrence only")
    let afterCompletion = Recurrence(frequency: .daily, anchor: .completionDate)
    check(RecurrenceEngine.upcoming(rule: afterCompletion, from: start, count: 2, now: start, calendar: zone)
        == [local(29, 3), local(30, 2)], "a repeat counted from completion returns to its clock after a missing hour")
}

// MARK: - Regressions found by code review

do {
    // A decimal in a title must not be read as a date.
    for text in ["upgrade to swift 6.2", "buy 2.5 kg flour", "read chapter 3.1"] {
        let parsed = DateParser.parse(text, reference: reference)
        check(parsed.date == nil, "no date from “\(text)”", describe(parsed.date))
        check(parsed.consumedRanges.isEmpty, "“\(text)” left intact", "\(consumed(parsed, in: text))")
    }
    // A slash date still parses.
    let slash = DateParser.parse("ship it 25/12", reference: reference)
    check(day(slash.date)?.day == 25 && day(slash.date)?.month == 12, "25/12 still parses", describe(slash.date))
}

do {
    // Dotted meridiem: "\\b" after a "." can never match.
    let parsed = DateParser.parse("call at 9 p.m.", reference: reference)
    check(day(parsed.date)?.hour == 21, "9 p.m. is 21:00", describe(parsed.date))
    check(consumed(parsed, in: "call at 9 p.m.") == ["at 9 p.m."], "meridiem consumed", "\(consumed(parsed, in: "call at 9 p.m."))")

    let plain = DateParser.parse("call at 9pm", reference: reference)
    check(day(plain.date)?.hour == 21, "9pm still 21:00", describe(plain.date))
    let morning = DateParser.parse("call at 9 a.m.", reference: reference)
    check(day(morning.date)?.hour == 9, "9 a.m. is 09:00", describe(morning.date))
}

do {
    // "tonight" is today with no time of its own, as the design's capture reads it.
    let parsed = DateParser.parse("dinner tonight", reference: reference)
    let d = day(parsed.date)
    check(d?.day == 3 && d?.hour == 0, "tonight is due today", describe(parsed.date))
    check(!parsed.includesTime, "tonight carries no time")
    check(consumed(parsed, in: "dinner tonight") == ["tonight"], "tonight consumed", "\(consumed(parsed, in: "dinner tonight"))")
    check(parsed.consumedParts == [.day], "tonight is read as a day")

    let timed = DateParser.parse("dinner tonight at 7pm", reference: reference)
    check(day(timed.date)?.day == 3 && day(timed.date)?.hour == 19 && timed.includesTime,
          "tonight takes a time typed with it", describe(timed.date))
}

do {
    // "next week" is next Monday: from Wednesday 3 June that's the 8th, and
    // from Monday 8 June the Monday after.
    let parsed = DateParser.parse("plan the offsite next week", reference: reference)
    check(day(parsed.date)?.day == 8 && !parsed.includesTime, "next week is next Monday", describe(parsed.date))
    check(consumed(parsed, in: "plan the offsite next week") == ["next week"], "next week consumed",
          "\(consumed(parsed, in: "plan the offsite next week"))")
    let monday = calendar.date(bySetting: .day, value: 8, of: reference)!
    let fromMonday = DateParser.parse("plan next week", reference: monday)
    check(day(fromMonday.date)?.day == 15, "next week from a Monday is the following Monday", describe(fromMonday.date))
}

do {
    // Each consumed range says what it was read as, so capture can tint and
    // preview exactly what it saves.
    let parsed = DateParser.parse("call mum tomorrow at 6pm every week", reference: reference)
    check(parsed.consumedParts == [.recurrence, .day, .time], "parts follow the consumed ranges", "\(parsed.consumedParts)")
    let ns = "call mum tomorrow at 6pm every week" as NSString
    check(parsed.consumedRanges.map { ns.substring(with: $0) } == ["every week", "tomorrow", "at 6pm"],
          "consumed ranges cover the phrases", "\(parsed.consumedRanges.map { ns.substring(with: $0) })")
    check(DateParser.parse("plain task", reference: reference).consumedParts.isEmpty, "nothing consumed, no parts")
}

do {
    // A repeat rule must not count as an explicit day: 06:00 has passed at the
    // 10:00 reference, so this should roll to tomorrow.
    let parsed = DateParser.parse("standup every day at 6am", reference: reference)
    let d = day(parsed.date)
    check(d?.day == 4 && d?.hour == 6, "repeat + past time rolls forward", describe(parsed.date))
    check(parsed.recurrence?.frequency == .daily, "still daily")
}

do {
    // Monthly with no explicit day-of-month used to stick after clamping:
    // Jan 31 → Feb 28 → Mar 28 → Apr 28 forever.
    // `anchored(to:)` is what the store applies when the rule is attached.
    let rule = Recurrence(frequency: .monthly, interval: 1).anchored(to: date(2026, 1, 31))
    check(rule.dayOfMonth == 31, "monthly rule pins the intended day", "\(rule.dayOfMonth ?? -1)")
    var cursor = date(2026, 1, 31)
    var seen: [Int] = []
    for _ in 0..<3 {
        guard let next = RecurrenceEngine.nextDate(rule: rule, dueDate: cursor, completedAt: cursor) else { break }
        seen.append(day(next)?.day ?? 0)
        cursor = next
    }
    check(seen == [28, 31, 30], "monthly recovers the 31st after clamping", "\(seen)")
}

do {
    // (year - startYear) * 52 drifts: 3-weekly from mid-December.
    let rule = Recurrence(frequency: .weekly, interval: 3, weekdays: [3])
    let start = date(2026, 12, 15)
    let next = RecurrenceEngine.nextDate(rule: rule, dueDate: start, completedAt: start)
    let gap = calendar.dateComponents([.day], from: start, to: next ?? start).day ?? 0
    check(gap == 21, "every 3 weeks across a year boundary is 21 days", "\(gap) days")
}

do {
    // Reference is a Wednesday. A Monday-only rule should start next Monday,
    // not today.
    let parsed = DateParser.parse("book flights every monday", reference: reference)
    let d = day(parsed.date)
    check(d?.day == 8, "weekday rule starts on its first matching day", describe(parsed.date))
    check(parsed.recurrence?.weekdays == [2], "monday captured")

    // With a time, still the first matching day, not tomorrow.
    let timed = DateParser.parse("water the plants every monday 9am", reference: reference)
    check(day(timed.date)?.day == 8 && day(timed.date)?.hour == 9 && timed.includesTime,
          "a weekday rule with a time starts on its first matching day", describe(timed.date))

    // A rule that matches today starts today.
    let wed = DateParser.parse("standup every wednesday", reference: reference)
    check(day(wed.date)?.day == 3, "rule matching today starts today", describe(wed.date))

    // Weekday-agnostic rules still start today.
    let daily = DateParser.parse("water plants every day", reference: reference)
    check(day(daily.date)?.day == 3, "daily rule still starts today", describe(daily.date))

    // Reference is Wednesday; "every weekend" should reach Saturday.
    let weekend = DateParser.parse("tidy up every weekend", reference: reference)
    check(day(weekend.date)?.day == 6, "weekend rule starts Saturday", describe(weekend.date))
}

// MARK: - Recurrence descriptions

check(Recurrence.daily.displayText == "Every day", "daily text", Recurrence.daily.displayText)
check(Recurrence.weekdaysOnly.displayText == "Every weekday", "weekday text", Recurrence.weekdaysOnly.displayText)
check(
    Recurrence(frequency: .daily, interval: 3).displayText == "Every 3 days",
    "interval text",
    Recurrence(frequency: .daily, interval: 3).displayText
)

do {
    // One weekday in full, as the design's "Every Wednesday"; several stay short.
    let wednesday = Calendar.current.weekdaySymbols[3]
    let single = Recurrence(frequency: .weekly, weekdays: [4]).displayText
    check(single == "Every \(wednesday)", "one weekday reads in full", single)
    let captured = DateParser.parse("water the planters every wednesday").recurrence?.displayText
    check(captured == "Every \(wednesday)", "captured weekday reads in full", captured ?? "nil")
    let short = Calendar.current.shortWeekdaySymbols
    let pair = Recurrence(frequency: .weekly, weekdays: [5, 2]).displayText
    check(pair == "Every \([short[1], short[4]].formatted(.list(type: .and)))", "several weekdays stay short", pair)
}

do {
    let encoded = Recurrence.weekdaysOnly.jsonData
    let decoded = Recurrence.decode(encoded)
    check(decoded == Recurrence.weekdaysOnly, "round-trips through JSON")
}

// MARK: - Change log writes

do {
    // A list document line written from 0 s to 12 s saves its one entry as
    // it ends, and the log records "Added" then. Its saved history is the
    // log's; what else saved about it meanwhile, over MCP, still shows.
    let line = UUID(), other = UUID(), list = UUID()
    let start = reference
    var writes = NXLogWrites()
    writes.note([line], at: start.addingTimeInterval(12))
    check(writes.wrote(at: start.addingTimeInterval(12), about: [line, list]), "a line's entry saved as it ends is the log's")
    check(!writes.wrote(at: start.addingTimeInterval(4), about: [line, list]),
          "the line's task changed elsewhere while it was written still shows")
    check(!writes.wrote(at: start.addingTimeInterval(12), about: [other, list]), "another task's history saved then still shows")
    check(!writes.wrote(at: start.addingTimeInterval(16), about: [line, list]), "the line's history saved well after it ended shows")

    // A change the log recorded covers what it covered around its moment;
    // one that covered nothing, everything then.
    writes.note([other], at: start.addingTimeInterval(100))
    check(writes.wrote(at: start.addingTimeInterval(102), about: [nil, other]), "a change covers its tasks just after it")
    check(!writes.wrote(at: start.addingTimeInterval(105), about: [other]), "but not 5 s after it")
    check(!writes.wrote(at: start.addingTimeInterval(101), about: [line]), "nor another task")
    writes.note([], at: start.addingTimeInterval(200))
    check(writes.wrote(at: start.addingTimeInterval(199), about: [line]), "a change that covered nothing covers everything then")
}

// MARK: - Saved changes

do {
    // Newest first, as Changes reads saved history.
    let trash = UUID(), move = UUID(), list = UUID(), copy = UUID(), restore = UUID()
    let facts = [
        NXSavedFact(batch: trash, kind: "deleted", key: "deleted"),
        NXSavedFact(batch: trash, kind: "deleted", key: "deleted"),
        NXSavedFact(batch: trash, kind: "deleted", key: "deleted"),
        NXSavedFact(batch: move, kind: "moved", key: "moved Work"),
        NXSavedFact(batch: move, kind: "renamed"),
        NXSavedFact(batch: move, kind: "moved", key: "moved Home"),
        NXSavedFact(batch: move, kind: "moved", key: "moved Work"),
        // A list trashed: its tasks' trash, saved after it, read as its row.
        NXSavedFact(batch: list, kind: "deleted", key: "deleted"),
        NXSavedFact(batch: list, kind: "deleted", key: "deleted"),
        NXSavedFact(batch: list, kind: "listDeleted", takes: "deleted"),
        // A list copied, and a list restored, whose own event keys like its tasks'.
        NXSavedFact(batch: copy, kind: "listCreated", takes: "created"),
        NXSavedFact(batch: copy, kind: "created", key: "created A"),
        NXSavedFact(batch: copy, kind: "created", key: "created B"),
        NXSavedFact(batch: restore, kind: "restored", key: "restored L"),
        NXSavedFact(batch: restore, kind: "restored", takes: "restored"),
        // History saved before batches, and a list document line's, each alone.
        NXSavedFact(batch: nil, kind: "deleted", key: "deleted"),
        NXSavedFact(batch: nil, kind: "deleted", key: "deleted"),
    ]
    let rows = NXSavedChanges.rows(facts)
    check(rows == [[0, 1, 2], [3, 6], [4], [5], [9, 7, 8], [10, 11, 12], [14, 13], [15], [16]],
          "one change's tasks read as one row, a list's with its own event first", "\(rows)")
    check(NXSavedChanges.rows([]).isEmpty, "no history, no rows")
    // Another change's tasks never join the row, however alike.
    let other = UUID()
    check(NXSavedChanges.rows([NXSavedFact(batch: trash, kind: "deleted", key: "deleted"),
                               NXSavedFact(batch: other, kind: "deleted", key: "deleted"),
                               NXSavedFact(batch: other, kind: "listDeleted", takes: "deleted")]) == [[0], [2, 1]],
          "a change's rows hold only its own history")
}

do {
    // A row's tasks as the log counts them.
    let parent = UUID(), sub = UUID(), deep = UUID(), beside = UUID(), repeatID = UUID(), reset = UUID(), resetDeep = UUID()
    let parents = [sub: parent, deep: sub, reset: repeatID, resetDeep: reset]
    let lookup: (UUID) -> UUID? = { parents[$0] }
    let tree = [parent, sub, deep, beside].map { NXSavedTask(id: $0) }
    check(NXSavedChanges.counted(tree, kind: "moved", parent: lookup) == [0, 3], "a move counts the tasks it was about, not their subtasks")
    check(NXSavedChanges.counted(tree, kind: "completed", parent: lookup) == [0, 1, 2, 3],
          "a completion counts every task that closed, subtasks too")
    check(NXSavedChanges.counted(tree, kind: "deleted", parent: lookup).count == 4, "a trash counts every task")
    let rolled = [NXSavedTask(id: repeatID, rolls: true), NXSavedTask(id: reset, rolls: true),
                  NXSavedTask(id: resetDeep, rolls: true), NXSavedTask(id: beside)]
    check(NXSavedChanges.counted(rolled, kind: "completed", parent: lookup) == [0, 3],
          "a repeat counts once, its subtasks it reset at any depth left out")
    // A subtask whose parent's event isn't in the row is still one under the repeat.
    check(NXSavedChanges.counted([rolled[0], rolled[2]], kind: "completed", parent: lookup) == [0],
          "a repeat's deeper subtask stays left out past a parent the row doesn't hold")
}

// MARK: - Durations

do {
    let typed: [(String, Int?)] = [
        ("45", 45), ("45m", 45), ("45 min", 45), (" 45 Minutes ", 45), ("1h", 60), ("1 hour", 60),
        ("1h30", 90), ("1h30m", 90), ("1h 30m", 90), ("1 h 30 min", 90), ("1 hour and 30 minutes", 90),
        ("1.5h", 90), ("1,5 h", 90), ("1.5", 90), ("0.25 hours", 15), ("1:15", 75), ("0:45", 45), ("2hrs", 120),
        ("", nil), ("soon", nil), ("0", nil), ("-5", nil), ("30 45", nil), ("1h 2h", nil), ("30m 1h", nil),
        ("1:5", nil), ("1:75", nil), ("1h 30m 5", nil), ("5 days", nil), ("1..5h", nil), ("99999h", nil),
    ]
    for (text, expected) in typed {
        let minutes = DurationText.minutes(from: text)
        check(minutes == expected, "“\(text)” reads as \(expected.map { "\($0) min" } ?? "no duration")", "\(String(describing: minutes))")
    }
    check(DurationText.text(for: 30) == "30 min" && DurationText.text(for: 60) == "1 h" && DurationText.text(for: 95) == "1 h 35 min",
          "durations show in hours and minutes")
    for minutes in [5, 45, 60, 90, 125, 600] {
        check(DurationText.minutes(from: DurationText.text(for: minutes)) == minutes, "\(minutes) min reads back as shown")
    }
}

// MARK: - Note Markdown

do {
    /// The kinds of span that cover exactly `piece`, its `nth` occurrence in `text`.
    func kinds(_ text: String, _ piece: String, nth: Int = 0) -> [NoteMarkdown.Kind] {
        let source = text as NSString
        var range = NSRange(location: 0, length: 0)
        var from = 0
        for _ in 0...nth {
            range = source.range(of: piece, range: NSRange(location: from, length: source.length - from))
            from = NSMaxRange(range)
        }
        return NoteMarkdown.spans(in: text).filter { $0.range == range }.map(\.kind)
    }
    check(kinds("# Plan", "# ") == [.marker] && kinds("# Plan", "Plan") == [.heading(1)], "a heading's hashes are syntax, its text the heading")
    check(kinds("### Small", "Small") == [.heading(3)], "three hashes are the third level")
    check(kinds("####x", "####x").isEmpty && NoteMarkdown.spans(in: "#tag").isEmpty, "a tag or four hashes aren't a heading")
    let inline = "Some **bold**, *slanted*, ~~gone~~ and `code *here*`"
    check(kinds(inline, "bold") == [.bold] && kinds(inline, "**") == [.marker] && kinds(inline, "**", nth: 1) == [.marker],
          "bold text between its markers", "\(NoteMarkdown.spans(in: inline))")
    check(kinds(inline, "slanted") == [.italic] && kinds(inline, "gone") == [.strike], "italic and struck text")
    check(kinds(inline, "code *here*") == [.code] && kinds(inline, "here").isEmpty, "nothing inside code is emphasis")
    check(kinds("_under_ score", "under") == [.italic], "underscores slant too")
    check(NoteMarkdown.spans(in: "2 * 3 * 4 and snake_case_name").isEmpty, "arithmetic and snake case stay as written")
    let link = "Read [the spec](https://example.com/a_b_c) first"
    check(kinds(link, "the spec") == [.link] && kinds(link, "[") == [.marker] && kinds(link, "](https://example.com/a_b_c)") == [.marker],
          "a link shows its text, its address is syntax")
    let bare = "See https://example.com/x_y_z. Then"
    check(kinds(bare, "https://example.com/x_y_z") == [.url], "a bare address, without the full stop after it", "\(NoteMarkdown.spans(in: bare))")
    check(!NoteMarkdown.spans(in: bare).contains { $0.kind == .italic }, "an address's underscores aren't emphasis")
    check(kinds("- milk", "- milk") == [.listItem(indent: 2)] && kinds("- milk", "- ") == [.bullet], "a bullet hangs its item")
    check(kinds("  12. twelfth", "  12. twelfth") == [.listItem(indent: 6)], "a numbered item hangs past its number")
    check(kinds("- [x] shipped", "shipped") == [.done] && kinds("- [x] shipped", "- [x] ") == [.bullet], "a ticked item's text is done")
    check(kinds("- [ ] todo", "todo").isEmpty, "an open item's text is plain")
    check(kinds("> quoted", "quoted") == [.quote] && kinds("> quoted", "> ") == [.marker], "a quote's text, its mark syntax")
    check(kinds("---", "---") == [.bullet], "a rule stays shown")
    let fence = "```\nlet *x* = 1\n```\n*after*"
    check(kinds(fence, "let *x* = 1") == [.codeBlock] && kinds(fence, "x").isEmpty, "a fenced block is code, with no emphasis")
    check(kinds(fence, "after") == [.italic], "emphasis resumes after the fence")
    check(NoteMarkdown.spans(in: "").isEmpty && NoteMarkdown.spans(in: "plain words\nmore").isEmpty, "plain text has no spans")

    check(NoteMarkdown.continuation(of: "- a") == .next("- ") && NoteMarkdown.continuation(of: "  * b") == .next("  * "),
          "Return starts the next bullet at the same depth")
    check(NoteMarkdown.continuation(of: "3. c") == .next("4. ") && NoteMarkdown.continuation(of: "9) d") == .next("10) "),
          "a numbered list counts on")
    check(NoteMarkdown.continuation(of: "- [x] d") == .next("- [ ] "), "the next task starts unticked")
    check(NoteMarkdown.continuation(of: "- ") == .end(bulletLength: 2) && NoteMarkdown.continuation(of: "- [ ] ") == .end(bulletLength: 6),
          "Return on an empty item ends the list")
    check(NoteMarkdown.continuation(of: "text") == nil && NoteMarkdown.continuation(of: "-dash") == nil, "other lines just break")

    let maps = "https://www.google.com/maps/place/Kyoto+Railway+Museum/@34.98,135.74,15z"
    check(NoteMarkdown.soleLink(in: "  \(maps)\n") == URL(string: maps), "a note that's one bare address is that link")
    check(NoteMarkdown.soleLink(in: "[Ryokan](https://example.com/r)") == URL(string: "https://example.com/r"),
          "a note that's one Markdown link is its address")
    check(NoteMarkdown.soleLink(in: "Booking: \(maps)") == nil && NoteMarkdown.soleLink(in: "\(maps)\n\(maps)") == nil,
          "words or a second line make it a note")
    check(NoteMarkdown.soleLink(in: "javascript:alert(1)") == nil && NoteMarkdown.soleLink(in: "[x](file:///etc/hosts)") == nil
          && NoteMarkdown.soleLink(in: "https://") == nil, "only web, mail and Openlist addresses open")
    check(NoteMarkdown.shortAddress(URL(string: maps)!) == "google.com/maps"
          && NoteMarkdown.shortAddress(URL(string: "https://example.com")!) == "example.com", "an address named by its host and first step")
    check(NoteMarkdown.plainText("## Plan\nGet **¥80,000** — [rates](https://example.com/x)\n\n\n- [x] Compare\n- [ ] Order")
          == "Plan\nGet ¥80,000 — rates\n\n• Compare\n• Order", "plain text drops the syntax, keeps the words",
          NoteMarkdown.plainText("## Plan\nGet **¥80,000** — [rates](https://example.com/x)\n\n\n- [x] Compare\n- [ ] Order"))
    check(NoteMarkdown.plainText("See \(maps) now") == "See google.com/maps now", "a bare address reads as where it goes")
    check(NoteMarkdown.plainText("```\nlet x = 1\n```\n---\n> said") == "let x = 1\n\nsaid", "fences and rules go, a quote's words stay",
          NoteMarkdown.plainText("```\nlet x = 1\n```\n---\n> said"))

    let doc = "## Plan\n- [ ] Pay\n  - [x] Ask\n1. One\n> said\n```\ncode\n```\n---\n\(maps)\n[Ryokan](https://example.com/r)\nwords"
    let lines = NoteMarkdown.lines(in: doc)
    check(lines.map(\.kind) == [.heading(2), .task(done: false), .task(done: true), .numbered, .quote, .fence, .code, .fence, .rule,
                                 .bookmark(URL(string: maps)!, title: nil), .bookmark(URL(string: "https://example.com/r")!, title: "Ryokan"),
                                 .text], "each line read for what it is", "\(lines.map(\.kind))")
    check(lines[2].depth == 1 && lines[1].depth == 0, "a list item's indent nests it")
    check((doc as NSString).substring(with: lines[1].prefix) == "- [ ] " && (doc as NSString).substring(with: lines[0].prefix) == "## ",
          "a line's syntax is its prefix")
    check(lines[0].hidesPrefix && lines[4].hidesPrefix && !lines[3].hidesPrefix && !lines[8].hidesPrefix,
          "headings, items and quotes hide their syntax; a number stays")
    check(NoteMarkdown.lines(in: "```\n- [ ] not a box\n").map(\.kind) == [.fence, .code], "nothing in a fence is a list")
    check(NoteMarkdown.lines(in: "- https://example.com").first?.kind == .bullet, "an item that's a link stays an item")
    check(NoteMarkdown.linkTitle(for: URL(string: maps)!) == "Kyoto Railway Museum", "a Maps place is named from its address")
    check(NoteMarkdown.linkTitle(for: URL(string: "https://www.example.com/books/2018/apr/07/the-overstory-review")!)
          == "The overstory review", "a page is named from its last step")
    check(NoteMarkdown.linkTitle(for: URL(string: "https://example.com/")!) == "example.com", "a site with no path is named for itself")
    check(NoteMarkdown.linkTitle(for: URL(string: "openlist://v1/A/task/B")!) == "A task in Openlist"
          && NoteMarkdown.shortAddress(URL(string: "openlist://v1/A/list/B")!) == "Openlist", "an item link is named for what it opens")
    check(NoteMarkdown.Block.matching("") == NoteMarkdown.Block.allCases, "an empty query lists every block")
    check(NoteMarkdown.Block.matching("che") == [.checklist] && NoteMarkdown.Block.matching("h2") == [.heading2]
          && NoteMarkdown.Block.matching("todo") == [.checklist], "a query finds a block by name or word")
    check(NoteMarkdown.Block.heading2.line(from: "- [ ] Pay") == ("## Pay", 3), "turning a line keeps its words, not its syntax")
    check(NoteMarkdown.Block.code.line(from: "") == ("```\n\n```", 4) && NoteMarkdown.Block.text.line(from: "> said") == ("said", 0),
          "a code block opens with its caret inside; text takes the syntax off")
    check(NoteMarkdown.toggledTask("  - [ ] Pay") == "  - [x] Pay" && NoteMarkdown.toggledTask("- [X] Pay") == "- [ ] Pay"
          && NoteMarkdown.toggledTask("- Pay") == nil, "a box ticks and unticks")
    check(NoteMarkdown.isChecklistShortcut("[]") && NoteMarkdown.isChecklistShortcut("  [ ]") && !NoteMarkdown.isChecklistShortcut("[x]"),
          "[] and [ ] are the box's shortcut")
    let linked = NoteMarkdown.spans(in: "See [it](https://a.b/c) now").first { $0.kind == .link }
    check(linked?.address == "https://a.b/c" && linked?.group == NSRange(location: 4, length: 19), "a link knows where it goes and its extent")
    check(NoteMarkdown.spans(in: "go openlist://v1/A/task/B now").contains { $0.kind == .url }, "an item link in a sentence is a link")
}

// MARK: - Planning dates

// The design's own moment: Saturday 5 December 2026, 13:42, as the date
// panel and capture artboards are drawn. A fixed English calendar keeps the
// words the same wherever the checks run.
let designCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_GB")
    calendar.timeZone = Calendar.current.timeZone
    return calendar
}()
let saturday = designCalendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 13, minute: 42))!
@MainActor func on(_ day: Int, _ hour: Int? = nil, _ minute: Int = 0) -> Date {
    designCalendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour ?? 0, minute: hour == nil ? 0 : minute))!
}

do {
    // Everything the date panel's script parses.
    func typed(_ text: String) -> TaskWhen? { DateParser.parseWhen(text, reference: saturday, calendar: designCalendar) }
    check(typed("fri 3pm") == TaskWhen(date: on(11, 15), includesTime: true), "fri 3pm is Friday 11 at 15:00", "\(String(describing: typed("fri 3pm")))")
    check(typed("3pm") == TaskWhen(date: on(5, 15), includesTime: true), "3pm alone is today at 15:00")
    check(typed("12pm") == TaskWhen(date: on(5, 12), includesTime: true), "12pm is noon")
    check(typed("9am") == TaskWhen(date: on(5, 9), includesTime: true), "9am alone is today, even after nine")
    check(typed("12am") == TaskWhen(date: on(5, 0), includesTime: true), "12am is midnight")
    check(typed("15:00") == TaskWhen(date: on(5, 15), includesTime: true), "15:00 is today at 15:00")
    check(typed("at 18:30") == TaskWhen(date: on(5, 18, 30), includesTime: true), "at 18:30 keeps its minutes")
    check(typed("tomorrow") == .day(on(6), calendar: designCalendar), "tomorrow")
    check(typed("none") == .unscheduled && typed("No date") == .unscheduled && typed(" clear ") == .unscheduled,
          "none, no date and clear are no day at all")
    check(typed("nonesuch") == nil && typed("clearing") == nil, "only the whole words clear a day")
    check(typed("tom") == .day(on(6), calendar: designCalendar) && typed("tomo") == typed("tom"), "tom and tomo are tomorrow while typing")
    check(typed("tomorrow 9am") == TaskWhen(date: on(6, 9), includesTime: true), "tomorrow 9am")
    check(typed("tod") == .day(on(5), calendar: designCalendar) && typed("today") == typed("tod"), "today, typed or partly")
    check(typed("tonight") == .evening(of: on(5), calendar: designCalendar) && typed("toni") == typed("tonight"), "tonight is this evening")
    check(typed("evening") == typed("tonight") && typed("eve") == typed("tonight"), "evening is tonight")
    check(typed("tonight 9pm") == TaskWhen(date: on(5, 21), includesTime: true, isEvening: true), "tonight 9pm keeps the time and the evening")
    check(typed("tomorrow evening") == .evening(of: on(6), calendar: designCalendar), "tomorrow evening")
    check(typed("someday") == .someday && typed("some") == .someday && typed("someday 3pm") == .someday, "someday, with no day or time")
    check(typed("next week") == .day(on(7), calendar: designCalendar) && typed("next w") == typed("next week"),
          "next week is the coming Monday, as capture reads it")
    check(typed("mon") == .day(on(7), calendar: designCalendar) && typed("monday") == typed("mon") && typed("thurs") == .day(on(10), calendar: designCalendar),
          "weekday names, whole or from three letters")
    // The date panel on Saturday 5: "fri" is Fri 11, "next fri" a week
    // after (Fri 18), and today's weekday a week on, never today.
    check(typed("fri") == .day(on(11), calendar: designCalendar), "fri is the coming Friday")
    check(typed("sat") == .day(on(12), calendar: designCalendar), "today's weekday is a week on, never today")
    check(typed("next fri") == .day(on(18), calendar: designCalendar) && typed("next sat") == .day(on(12), calendar: designCalendar)
          && typed("next sun") == .day(on(13), calendar: designCalendar), "next <weekday> is a week after the coming one")
    check(typed("next we") == nil, "next we may still become next wednesday")
    check(typed("next wed") == .day(on(16), calendar: designCalendar) && typed("next wednesday") == typed("next wed"),
          "next wed is Wednesday a week after the coming one")
    check(typed("next wee") == .day(on(7), calendar: designCalendar) && typed("next w") == typed("next week"),
          "next w and next wee are next week")
    // Capture reads weekdays the same way as the panel.
    check(DateParser.parse("call mum fri", reference: saturday, calendar: designCalendar).date == on(11)
          && DateParser.parse("call mum next fri", reference: saturday, calendar: designCalendar).date == on(18)
          && DateParser.parse("call mum sat", reference: saturday, calendar: designCalendar).date == on(12)
          && DateParser.parse("call mum this sat", reference: saturday, calendar: designCalendar).date == on(5),
          "capture's weekdays match the panel's; \"this sat\" on a Saturday is today")
    // The panel's calendar is the one every phrase is read in.
    var farEast = Calendar(identifier: .gregorian)
    farEast.timeZone = TimeZone(identifier: "Pacific/Kiritimati")!
    let farDay = farEast.date(from: DateComponents(year: 2026, month: 12, day: 25))!
    check(DateParser.parseWhen("25 dec", reference: saturday, calendar: farEast) == .day(farDay, calendar: farEast)
          && DateParser.parseWhen("in 3 days", reference: saturday, calendar: farEast)?.date.map(farEast.startOfDay(for:))
              == DateParser.parseWhen("in 3 days", reference: saturday, calendar: farEast)?.date,
          "the panel reads every phrase in the calendar it's given")
    check(typed("25 dec") == .day(on(25), calendar: designCalendar) && typed("dec 25") == typed("25 dec"), "a day and month")
    check(typed("dec 25 3pm") == TaskWhen(date: on(25, 15), includesTime: true), "a day and month with a time")
    check(typed("in 3 days") == .day(on(8), calendar: designCalendar), "any whole phrase capture reads")
    for nonsense in ["", "  ", "fr", "xyz", "fri banana", "every monday", "25:00", "13pm", "call mum"] {
        check(typed(nonsense) == nil, "\"\(nonsense)\" isn't understood")
    }
}

do {
    // The words the panel and rows show.
    func describe(_ when: TaskWhen) -> String { when.description(now: saturday, calendar: designCalendar) }
    func label(_ when: TaskWhen) -> String { when.label(now: saturday, calendar: designCalendar) }
    check(describe(TaskWhen(date: on(11, 15), includesTime: true)) == "Friday 11 December, 15:00", "the preview line's full day and time",
          describe(TaskWhen(date: on(11, 15), includesTime: true)))
    check(describe(TaskWhen(date: on(7, 9), includesTime: true)) == "Monday 7 December, 09:00", "capture's understood line")
    check(describe(.day(on(5), calendar: designCalendar)) == "Today" && describe(.day(on(6), calendar: designCalendar)) == "Tomorrow",
          "today and tomorrow by name")
    check(describe(TaskWhen(date: on(5, 15), includesTime: true)) == "Today, 15:00", "today with a time")
    check(describe(.tonight(now: saturday, calendar: designCalendar)) == "Tonight" && describe(.someday) == "Someday", "tonight and someday")
    check(describe(.evening(of: on(6), calendar: designCalendar)) == "Tomorrow evening", "tomorrow's evening")
    check(describe(.day(on(5).addingTimeInterval(86_400 * 40), calendar: designCalendar)) == "Thursday 14 January 2027",
          "another year's day carries its year")
    check(label(.day(on(5), calendar: designCalendar)) == "Today" && label(.day(on(6), calendar: designCalendar)) == "Tomorrow"
          && label(.day(on(4), calendar: designCalendar)) == "Yesterday", "chip labels for nearby days")
    check(label(TaskWhen(date: on(11, 15), includesTime: true)) == "Fri 11 · 15:00", "a chip's day and time", label(TaskWhen(date: on(11, 15), includesTime: true)))
    check(label(.day(on(14), calendar: designCalendar)) == "Mon 14", "a day in the two-week grid")
    check(label(.someday) == "Someday" && label(.tonight(now: saturday, calendar: designCalendar)) == "Tonight" && label(.unscheduled) == "No date",
          "someday, tonight and no date")
    check(label(.day(on(31), calendar: designCalendar)) == "31 Dec", "a day past the grid by its date")
    check(TaskDeadline.label(on(5), now: saturday, calendar: designCalendar) == "Due today"
          && TaskDeadline.label(on(7), now: saturday, calendar: designCalendar) == "Due Mon"
          && TaskDeadline.label(on(18), now: saturday, calendar: designCalendar) == "Due 18 Dec", "deadline labels")
}

do {
    // The model's invariants, which the initialiser enforces.
    check(TaskWhen(date: on(5), includesTime: true, isEvening: true, isSomeday: true) == .someday, "someday has no day, time or evening")
    check(TaskWhen(date: nil, includesTime: true, isEvening: true) == .unscheduled, "no day has no time or evening")
    let timed = TaskWhen(date: on(7, 9, 30), includesTime: true)
    check(timed.moved(to: on(10), calendar: designCalendar) == TaskWhen(date: on(10, 9, 30), includesTime: true), "a day tapped keeps the time")
    check(TaskWhen.tonight(now: saturday, calendar: designCalendar).moved(to: on(6), calendar: designCalendar) == .day(on(6), calendar: designCalendar),
          "a day tapped for tonight's task is that day, not its evening")
    check(TaskWhen.someday.at(hour: 14, now: saturday, calendar: designCalendar) == TaskWhen(date: on(5, 14), includesTime: true),
          "a time for a Someday task plans it today")
    check(timed.withoutTime(calendar: designCalendar) == .day(on(7), calendar: designCalendar), "Any time drops the time")
    check(TaskWhen.nextWeek(now: on(7, 9), calendar: designCalendar) == .day(on(14), calendar: designCalendar), "next week from a Monday is the next Monday")
    check(TaskWhen.nextWeek(now: on(6, 9), calendar: designCalendar) == .day(on(14), calendar: designCalendar)
          && DateParser.parseWhen("next week", reference: on(6, 9), calendar: designCalendar) == .day(on(14), calendar: designCalendar),
          "next week from a Sunday skips tomorrow's Monday, so it never repeats Tomorrow")
    check(TaskWhen(date: on(5, 20), includesTime: true, isEvening: true).label(now: saturday, calendar: designCalendar) == "Tonight · 20:00"
          && TaskWhen(date: on(6, 20), includesTime: true, isEvening: true).label(now: saturday, calendar: designCalendar)
              == "Tomorrow · Evening · 20:00",
          "an evening keeps its time in the chip")
}

do {
    // Inline capture tokens: someday and tonight.
    let someday = DateParser.parse("learn the cello someday", reference: saturday)
    check(someday.isSomeday && someday.date == nil && !someday.isEmpty && someday.when == .someday, "someday plans a task for Someday")
    check(consumed(someday, in: "learn the cello someday") == ["someday"] && someday.consumedParts == [.day], "someday is consumed as a day")
    let tonight = DateParser.parse("dinner tonight", reference: saturday)
    check(tonight.isEvening && tonight.when?.isEvening == true && tonight.when?.date == designCalendar.startOfDay(for: saturday), "tonight is this evening")
    let timed = DateParser.parse("dinner tonight at 7pm", reference: saturday)
    check(timed.isEvening && timed.includesTime && timed.when == TaskWhen(date: on(5, 19), includesTime: true, isEvening: true), "tonight at 7pm")
    check(!DateParser.parse("call mum tomorrow", reference: saturday).isEvening, "other days aren't evenings")
    let monday = DateParser.parse("Call bakery about cakes mon 9am", reference: saturday)
    check(monday.when == TaskWhen(date: on(7, 9), includesTime: true), "mon 9am is Monday at 09:00")
    check(DateParser.parse("call tom about the deck", reference: saturday).isEmpty, "a name like Tom is never tomorrow in a title")
}

do {
    // A paused repeat makes no next occurrence, and older rules decode.
    var paused = Recurrence.weekly
    paused.isPaused = true
    check(RecurrenceEngine.nextDate(rule: paused, dueDate: on(7), completedAt: on(7, 12)) == nil, "a paused repeat has no next occurrence")
    paused.isPaused = false
    check(RecurrenceEngine.nextDate(rule: paused, dueDate: on(7), completedAt: on(7, 12)) != nil, "resumed, it repeats again")
    let old = Data(#"{"frequency":"weekly","interval":1,"weekdays":[2],"anchor":"dueDate","completedOccurrences":3}"#.utf8)
    let decoded = Recurrence.decode(old)
    check(decoded?.isPaused == false && decoded?.weekdays == [2] && decoded?.completedOccurrences == 3, "a rule saved before pausing decodes unpaused")
    var stored = Recurrence.daily
    stored.isPaused = true
    check(Recurrence.decode(stored.jsonData)?.isPaused == true, "a paused rule round-trips")
    check(stored.displayText == "Every day (paused)", "a paused rule says so")
}

do {
    // PhoneRepeatMove: just this time, or from now on.
    let mondays = Recurrence(frequency: .weekly, interval: 1, weekdays: [2])
    let thursday = on(10)
    let moved = mondays.keepingSchedule(of: on(7), calendar: designCalendar)
    check(moved.weekdays == [2] && Recurrence.decode(moved.jsonData) == moved, "a moved rule keeps its Monday across a save")
    check(RecurrenceEngine.nextDate(rule: moved, dueDate: thursday, completedAt: thursday, calendar: designCalendar) == on(14),
          "after a moved occurrence the series is back on Monday")
    let earlier = moved.keepingSchedule(of: thursday, calendar: designCalendar)
    check(RecurrenceEngine.upcoming(rule: earlier, from: on(6), count: 2, now: on(6), calendar: designCalendar)
        == [on(14), on(21)], "Monday moved twice and finished on Sunday does not repeat the Monday just done")
    let fortnightly = Recurrence(frequency: .weekly, interval: 2).keepingSchedule(of: on(7), calendar: designCalendar)
    check(RecurrenceEngine.nextDate(rule: fortnightly, dueDate: on(15), completedAt: on(15), calendar: designCalendar) == on(21),
          "moving across a week boundary preserves the two-week cycle")
    let jan = date(2026, 1, 31)
    let feb = date(2026, 2, 1)
    check(RecurrenceEngine.nextDate(rule: Recurrence.monthly.keepingSchedule(of: jan), dueDate: feb, completedAt: feb)
        == date(2026, 2, 28), "moving January's last day into February does not skip February")
    check(RecurrenceEngine.nextDate(rule: Recurrence.yearly.keepingSchedule(of: jan), dueDate: feb, completedAt: feb)
        == date(2027, 1, 31), "a one-off move leaves a yearly anniversary alone")
    let replacement = moved.replacingCadence(with: .daily)
    check(replacement == .daily, "an explicit change of cadence replaces the old schedule")
    let everyWeek = Recurrence.weekly.keepingSchedule(of: on(7), calendar: designCalendar)
    check(everyWeek.weekdays == [2], "an every-week rule learns its weekday before an occurrence moves")
    check(mondays.movingSchedule(from: on(7), to: thursday, calendar: designCalendar)?.weekdays == [5], "from now on it repeats on Thursdays")
    check(mondays.moveFromNowOnTitle(from: on(7), to: thursday, calendar: designCalendar) == "Repeat on Thursdays from now on",
          "the question's second answer names the day")
    check(Recurrence.daily.movingSchedule(from: on(7), to: thursday, calendar: designCalendar) == nil
          && Recurrence.daily.moveFromNowOnTitle(from: on(7), to: thursday, calendar: designCalendar) == nil, "a daily rule has no day to move")
    check(Recurrence.weekdaysOnly.movingSchedule(from: on(7), to: thursday, calendar: designCalendar) == nil, "a rule on several days only moves this time")
    // A rule with no day of its own, moved to the same weekday or day of the month, isn't changed.
    check(Recurrence.weekly.movingSchedule(from: on(7), to: on(14), calendar: designCalendar) == nil
          && Recurrence.weekly.moveFromNowOnTitle(from: on(7), to: on(14), calendar: designCalendar) == nil,
          "an every-week rule moved Monday to Monday asks nothing")
    check(Recurrence.weekly.movingSchedule(from: on(7), to: thursday, calendar: designCalendar)?.weekdays == [5],
          "an every-week rule moved to Thursday repeats on Thursdays")
    let unpinned = Recurrence.monthly
    let nextMonth = designCalendar.date(from: DateComponents(year: 2027, month: 1, day: 5))!
    check(unpinned.movingSchedule(from: on(5), to: nextMonth, calendar: designCalendar) == nil
          && unpinned.moveFromNowOnTitle(from: on(5), to: nextMonth, calendar: designCalendar) == nil,
          "a monthly rule moved to the same day of the month asks nothing")
    let monthly = Recurrence.monthly.anchored(to: on(5), calendar: designCalendar)
    check(monthly.movingSchedule(from: on(5), to: on(12), calendar: designCalendar)?.dayOfMonth == 12
          && monthly.moveFromNowOnTitle(from: on(5), to: on(12), calendar: designCalendar) == "Repeat on the 12th from now on",
          "a monthly rule moves to the new day of the month")
}

// MARK: - Summary

if failures == 0 {
    print("✅ \(checks) checks passed")
} else {
    print("❌ \(failures) of \(checks) checks failed")
}
exit(failures == 0 ? 0 : 1)
