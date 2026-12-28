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

    func run(_ work: TaskHandoff) async throws -> HandoffDraft {
        try await Task.sleep(for: mode == "slow" ? .seconds(600) : .seconds(1))
        if mode == "limit" { throw ChatGPTError.limit }
        switch work.action {
        case .checklist:
            return try HandoffDraft(text: """
            {"tasks":["Confirm the dates and number of guests","Compare rooms with a private bath","Check the dinner and cancellation policies","Reserve the room and save the confirmation"]}
            """, action: .checklist)
        case .research:
            if work.title.localizedCaseInsensitiveContains("Auckland") || mode == "comparison" {
                let hotels = ["Quay House", "Kauri Court", "Little Harbour"]
                let sources = hotels.enumerated().map { index, name in
                    HandoffDraft.Source("https://stay-\(index + 1).example/rooms", title: name, end: nil)!
                }
                return try HandoffDraft(text: """
                Three fictional stays · Sample rates for three nights

                | Stay | Total | Location | Cancellation |
                | --- | --- | --- | --- |
                | Quay House | NZ$690 | A short walk to the ferry terminal. | Flexible up to 48 hours before arrival. [1] |
                | Kauri Court | NZ$585 | Near the gardens and cafés. | Advance purchase, no refund. [2] |
                | Little Harbour | NZ$750 | On the waterfront, next to the marina. | Flexible until the day before arrival. [3] |

                No live rates or availability were checked.
                """, action: .research, sources: sources, searched: true)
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
