//
//  HandoffAnswers.swift
//  openlist
//

import Foundation
import Observation

/// An untouched field has no answer. In particular, displaying a calendar
/// never silently chooses today, and opening a guest picker never chooses one guest.
nonisolated struct HandoffFieldValue: Codable, Equatable, Sendable {
    enum Party: String, Codable, CaseIterable {
        case solo = "Just me", pair = "Two of us", family = "Family", other = "Someone else", group = "Group"
    }

    var party: Party?
    var adults = 1
    var children = 0
    var start: Date?
    var end: Date?
    // Calendar days, not instants. Older journals had no selection zone and
    // retain their original local interpretation.
    private var selectionZone: TimeZone?
    var nights: Int?
    var number: Int?
    var unit = "days"
    var text = ""
    var currency = Locale.current.currency?.identifier ?? "USD"
    var picks: Set<String> = []

    mutating func choose(_ party: Party) {
        self.party = party
        adults = switch party {
        case .solo, .other: 1
        case .pair, .family: 2
        case .group: 3
        }
        children = party == .family ? 1 : 0
        text = ""
    }

    /// A date chosen in Auckland still reads 14 March in Amsterdam.
    func localDay(_ date: Date?, in calendar: Calendar = .current) -> Date? {
        guard let date, let selectionZone, selectionZone != calendar.timeZone else { return date }
        var source = calendar
        source.timeZone = selectionZone
        let parts = source.dateComponents([.era, .year, .month, .day], from: date)
        return calendar.date(from: parts)
    }

    mutating func arrive(_ date: Date, calendar: Calendar = .current) {
        selectionZone = calendar.timeZone
        start = calendar.startOfDay(for: date)
        end = nights.flatMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: date)) }
    }

    /// First click establishes arrival, second completes the interval.
    /// Clicking an earlier day or starting again after a complete stay
    /// must never reuse the previous length.
    mutating func pickStayDay(_ date: Date, calendar: Calendar = .current) {
        if let start = localDay(start, in: calendar), end == nil, calendar.startOfDay(for: date) > start {
            leave(date, calendar: calendar)
        } else {
            if start != nil { nights = nil }
            arrive(date, calendar: calendar)
        }
    }

    func stayRange(in calendar: Calendar) -> ClosedRange<Date>? {
        guard let first = localDay(start, in: calendar), let last = localDay(end, in: calendar), last > first else { return nil }
        return first...last
    }

    mutating func leave(_ date: Date, calendar: Calendar = .current) {
        guard let start = localDay(start, in: calendar),
              let count = calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                                                  to: calendar.startOfDay(for: date)).day, count > 0 else { return }
        setNights(count, calendar: calendar)
    }

    mutating func setNights(_ value: Int, calendar: Calendar = .current) {
        guard (1...365).contains(value) else { return }
        nights = value
        if let start = localDay(start, in: calendar) { arrive(start, calendar: calendar) }
        else { end = nil }
    }

    func reply(to question: HandoffPlan.Question) -> String? {
        let detail = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch question.kind {
        case .guests:
            guard let party, (1...50).contains(adults), (0...50).contains(children) else { return nil }
            let people = "\(adults) \(adults == 1 ? "adult" : "adults")"
                + (children == 0 ? "" : ", \(children) \(children == 1 ? "child" : "children")")
            return [party.rawValue, people, detail].filter { !$0.isEmpty }.joined(separator: " · ")
        case .stay:
            guard let start, let end, let nights, end > start else { return nil }
            return "\(day(start)) to \(day(end)) · \(nights) \(nights == 1 ? "night" : "nights")"
        case .date: return start.map(day)
        case .duration: return number.map { "\($0) \($0 == 1 ? String(unit.dropLast()) : unit)" }
        case .count: return number.map(String.init)
        case .budget:
            guard detail.wholeMatch(of: /[0-9]{1,9}([.,][0-9]{1,2})?/) != nil,
                  let amount = Decimal(string: detail.replacingOccurrences(of: ",", with: "."), locale: Locale(identifier: "en_US_POSIX")),
                  amount > 0 else { return nil }
            return "\(currency) \(amount)"
        case .choice, .multiple:
            let selected = question.options.filter(picks.contains)
            return selected.isEmpty ? nil : selected.joined(separator: ", ")
        case .text: return detail.isEmpty ? nil : detail
        }
    }

    func incomplete(for question: HandoffPlan.Question) -> Bool {
        guard reply(to: question) == nil else { return false }
        return question.required || (question.kind == .stay && (start != nil || nights != nil))
            || (question.kind == .budget && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func day(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = selectionZone ?? .current
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// One draft per proposed task, shared by its task detail, Handoffs, and
/// a second window. Answering never sends anything.
@MainActor @Observable
final class HandoffProposal: Identifiable {
    let id: UUID
    let taskID: UUID
    let listID: UUID
    let title: String
    let created: Date
    let plan: HandoffPlan
    var ask: String { didSet { changed?() } }
    var answers: [HandoffFieldValue] { didSet { changed?() } }
    var extra = "" { didSet { changed?() } }
    @ObservationIgnored var changed: (() -> Void)?

    init(taskID: UUID, listID: UUID, title: String, plan: HandoffPlan, created: Date = .now, id: UUID = UUID()) {
        self.id = id
        self.taskID = taskID
        self.listID = listID
        self.title = title
        self.created = created
        self.plan = plan
        self.ask = plan.ask
        self.answers = plan.questions.map { _ in HandoffFieldValue() }
    }

    var missing: [Int] {
        plan.questions.indices.filter { answers[$0].incomplete(for: plan.questions[$0]) }
    }

    var canSend: Bool {
        missing.isEmpty && !ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var instructions: String {
        let replies: [String] = plan.questions.indices.compactMap { index in
            let question = plan.questions[index]
            guard let answer = answers[index].reply(to: question) else { return nil }
            return "\(question.label) \(answer)"
        }
        return ([ask] + replies + [extra]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
