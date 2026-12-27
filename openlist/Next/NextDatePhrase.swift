import Foundation

/// One parser for preview and Return. Keep the old repeat editor's support
/// for a date and a rule in a single phrase without accepting stray prose.
struct NXDatePhrase {
    let when: TaskWhen
    let recurrence: Recurrence?

    init?(_ text: String, request: NXDatePanelRequest, now: Date, calendar: Calendar) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let value = DateParser.parseWhen(text, reference: now, calendar: calendar) {
            guard !request.picksDeadline || value.isDeadlineDay || value == .unscheduled else { return nil }
            when = value
            recurrence = nil
            return
        }
        guard !request.picksDeadline, request.forNewTask || request.ids.count == 1 else { return nil }
        let parsed = DateParser.parse(text, reference: now, calendar: calendar)
        guard let rule = parsed.recurrence, let value = parsed.when, value.hasDay else { return nil }
        let remainder = NSMutableString(string: text)
        for range in parsed.consumedRanges.sorted(by: { $0.location > $1.location }) {
            remainder.replaceCharacters(in: range, with: " ")
        }
        guard (remainder as String).lowercased().split(separator: " ").allSatisfy({ ["on", "at", "by", "the"].contains($0) })
        else { return nil }
        when = value
        recurrence = rule
    }

    func label(deadline: Bool, now: Date, calendar: Calendar) -> String {
        if deadline { return when.date.map { TaskDeadline.label($0, now: now, calendar: calendar) } ?? "No deadline" }
        let day = when.description(now: now, calendar: calendar)
        return recurrence.map { "\(day) · \($0.displayText)" } ?? day
    }
}
