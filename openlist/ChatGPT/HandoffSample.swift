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
                                            scopes: ["resource.invoke", ChatGPTAuthorization.permission])))
        accounts.selected = "sample"
        return accounts
    }

    func read() -> ChatGPTAccounts? { saved ?? (connected ? account : nil) }
    func write(_ value: ChatGPTAccounts) { saved = value }

    func run(_ work: TaskHandoff) async throws -> HandoffResult {
        try await Task.sleep(for: mode == "slow" ? .seconds(30) : .seconds(1))
        if mode == "limit" { throw ChatGPTError.limit }
        switch work.action {
        case .checklist:
            return try HandoffResult(text: """
            {"tasks":["Confirm the dates and number of guests","Compare rooms with a private bath","Check the dinner and cancellation policies","Reserve the room and save the confirmation"]}
            """, action: .checklist)
        case .research:
            let url = "https://www.japan.travel/en/guide/japanese-ryokan/"
            let source = HandoffResult.Source(url, title: "Japanese ryokan · Japan Travel", end: nil)!
            return try HandoffResult(text: """
            Check whether dinner is included before booking. Some ryokan serve dinner at a set time, so confirm the latest check-in with the inn. [Japan Travel](\(url))

            Ask whether you can reserve a private bath and whether there’s a separate fee.
            """, action: .research, sources: [source], searched: true)
        case .enrich:
            return try HandoffResult(text: """
            Hello, do you have a room for two with a private bath? Please let me know whether dinner and breakfast are included and how late we can check in.
            """, action: .enrich)
        case .code:
            return try HandoffResult(text: "func total(rate: Int, nights: Int) -> Int {\n    rate * nights\n}", action: .code)
        }
    }
}
#endif
