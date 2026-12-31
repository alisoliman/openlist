//
//  HandoffSample.swift
//  openlist
//

#if DEBUG
import Foundation

/// Only isolated UI tests and review copies can opt in. No Keychain, browser,
/// network, CLI, or credentials from the host Mac are used for these fixtures.
final class HandoffSample: ChatGPTAccountStorage {
    static var current: HandoffSample? {
        guard ReviewSession.identifier != nil, let mode = ProcessInfo.processInfo.environment["OpenlistReviewHandoff"]
        else { return nil }
        return HandoffSample(mode: mode)
    }

    #if os(macOS)
    // Only the offline Agents Lab installs a responder for manual pickup.
    var stepDot: ((UUID) -> Void)?
    #endif

    private let mode: String
    private var saved: ChatGPTAccounts?
    var connected: Bool { mode != "off" }

    init(mode: String) { self.mode = mode }

    var account: ChatGPTAccounts {
        var accounts = ChatGPTAccounts()
        accounts.update(.init(id: "sample", subject: "sample", email: "alex@example.com",
                              tokens: .init(access: "", refresh: nil, idToken: "", expires: .distantFuture,
                                            scopes: ["resource.invoke", ChatGPTAuthorization.permission]),
                              suggestHandoffs: mode == "smart"))
        accounts.selected = "sample"
        return accounts
    }

    func read() -> ChatGPTAccounts? { saved ?? (connected ? account : nil) }
    func write(_ value: ChatGPTAccounts) { saved = value }

    func plan(_ title: String) async throws -> HandoffPlan {
        try await Task.sleep(for: mode == "slow" ? .seconds(30) : .milliseconds(260))
        if mode == "limit" { throw ChatGPTError.limit }
        if title.localizedCaseInsensitiveContains("hotel") || title.localizedCaseInsensitiveContains("ryokan") {
            return HandoffPlan(intent: .research, ask: "Compare three stays by total price, location and cancellation policy.", questions: [
                .init(kind: .guests, label: "Who’s staying?"),
                .init(kind: .stay, label: "When are you staying?"),
                .init(kind: .budget, label: "Budget per night", required: false),
                .init(kind: .multiple, label: "What matters most?", options: ["Walkable", "Free cancellation", "Breakfast", "Parking"], required: false),
            ])
        }
        if title.localizedCaseInsensitiveContains("milk") || title.localizedCaseInsensitiveContains("bins") {
            return HandoffPlan(intent: .none, ask: "", questions: [])
        }
        if title.localizedCaseInsensitiveContains("email") {
            return HandoffPlan(intent: .note, ask: "Draft a short email I can review.", questions: [
                .init(kind: .text, label: "Who is it for?"),
                .init(kind: .choice, label: "How should it sound?", options: ["Friendly", "Formal", "Direct"]),
            ])
        }
        return HandoffPlan(intent: .checklist, ask: "Make a realistic plan in small steps.", questions: [
            .init(kind: .date, label: "When do you want to finish?", required: false),
            .init(kind: .duration, label: "How much time do you have?", required: false),
        ])
    }

    /// Both sample responders use the same prices, dates and cancellation terms.
    static func stays(_ work: TaskHandoff, updates: [String] = [], defaultNights: Int? = nil, prior: String? = nil)
        -> (text: String, sources: [HandoffDraft.Source]) {
        let lines = work.instructions.split(separator: "\n")
        let stay = lines.first { $0.hasPrefix("When are you staying?") }
        let count = stay?.split(separator: " ").dropLast().last.flatMap { Int($0) }
        let nights = count.flatMap { (1...365).contains($0) ? $0 : nil } ?? defaultNights
        let heading = nights == nil ? "Per night" : "Total"
        let words = ([work.instructions] + updates).joined(separator: " ").lowercased()
        let flexible = words.contains("free cancellation") || words.contains("refundable only")
        let cheapest = words.contains("cheapest") || words.contains("lowest price")
        let offers = [
            (name: "Quay House", rate: 230, location: "Near the ferry terminal", terms: "Free until 48 hours before arrival"),
            (name: "Kauri Court", rate: 195, location: "Near the gardens", terms: "Nonrefundable"),
            (name: "Little Harbour", rate: 250, location: "On the waterfront", terms: "Free until the day before arrival")
        ]
        // A revision gets only the selected draft. Never reintroduce a
        // discarded stay while demonstrating a narrower search.
        var choices = offers.indices.filter { index in prior?.contains(offers[index].name) ?? true }
        let priorChoices = choices
        if flexible { choices.removeAll { offers[$0].terms == "Nonrefundable" } }
        if choices.isEmpty, let index = priorChoices.first {
            let stay = offers[index]
            let source = HandoffDraft.Source("https://stay-\(index + 1).example/rooms", title: stay.name, end: nil)!
            return ("None of the selected stays has free cancellation. \(stay.name) is nonrefundable. [1]\n\nFictional sample.", [source])
        }
        if cheapest, let best = choices.min(by: { offers[$0].rate < offers[$1].rate }) { choices = [best] }
        let rows = choices.enumerated().map { row, index in
            let offer = offers[index]
            return "| \(offer.name) | NZ$\(offer.rate * (nights ?? 1)) | \(offer.location) | \(offer.terms). [\(row + 1)] |"
        }
        let sources = choices.map { index in
            HandoffDraft.Source("https://stay-\(index + 1).example/rooms", title: offers[index].name, end: nil)!
        }
        let title = cheapest ? "Lowest sample price" : flexible ? "Free cancellation" : "Sample stays"
        let length = nights.map { $0 == 1 ? "1 night" : "\($0) nights" } ?? "Per night"
        let text = """
        \(title) · \(length)

        | Stay | \(heading) | Location | Cancellation |
        | --- | --- | --- | --- |
        \(rows.joined(separator: "\n"))

        Fictional stays and prices. No availability was checked.
        """
        return (text, sources)
    }

    func run(_ work: TaskHandoff, revision: TaskHandoff.Revision? = nil) async throws -> HandoffDraft {
        try await Task.sleep(for: mode == "slow" ? .seconds(600) : .seconds(1))
        if mode == "limit" { throw ChatGPTError.limit }
        switch work.action {
        case .checklist:
            return try HandoffDraft(text: """
            {"tasks":["Confirm the dates and number of guests","Compare rooms with a private bath","Check the dinner and cancellation policies","Reserve the room and save the confirmation"]}
            """, action: .checklist)
        case .research:
            if work.title.localizedCaseInsensitiveContains("Auckland") || mode == "comparison" {
                let comparison = Self.stays(work, updates: revision?.requests ?? [],
                                            defaultNights: mode == "comparison" ? 3 : nil, prior: revision?.draft)
                return try HandoffDraft(text: comparison.text, action: .research, sources: comparison.sources, searched: true)
            }
            let url = "https://www.japan.travel/en/guide/japanese-ryokan/"
            let source = HandoffDraft.Source(url, title: "Japanese ryokan · Japan Travel", end: nil)!
            return try HandoffDraft(text: """
            Check whether dinner is included before booking. Some ryokan serve dinner at a set time, so confirm the latest check-in with the inn. [Japan Travel](\(url))

            Ask whether you can reserve a private bath and whether there’s a separate fee.
            """, action: .research, sources: [source], searched: true)
        case .enrich:
            return try HandoffDraft(text: """
            Hello, do you have a room for two with a private bath? Please let me know whether dinner and breakfast are included and how late we can check in.
            """, action: .enrich)
        case .code:
            return try HandoffDraft(text: "func total(rate: Int, nights: Int) -> Int {\n    rate * nights\n}", action: .code)
        }
    }
}
#endif
