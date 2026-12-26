//
//  ChatGPTConnection.swift
//  openlist
//

import Foundation
import Observation

@MainActor @Observable
final class ChatGPTConnection {
    static let setting = "chatgpt.handoff.enabled"
    private static let pendingSignOut = "chatgpt.handoff.signOutPending"
    private let defaults: UserDefaults
    private let storage: (any ChatGPTAccountStorage)?
    let api: ChatGPTAPI
    private(set) var enabled: Bool
    private(set) var accounts = ChatGPTAccounts()
    private(set) var notice: String?
    private(set) var signingIn = false
    private(set) var signingOut = false
    private(set) var ready = false
    private(set) var models = [ChatGPTAPI.Model]()
    private(set) var handoffs = [UUID: Handoff]()
    @ObservationIgnored private var runs = [UUID: Task<Void, Never>]()
    var showWelcome = false
    var busy: Bool { signingIn || signingOut }
    var active: ChatGPTAccounts.Account? { accounts.active }
    var connected: Bool { enabled && ready && active?.tokens?.allowed == true && !defaults.bool(forKey: Self.pendingSignOut) }
    var selectedModel: ChatGPTAPI.Model? { models.first { $0.id == active?.model } ?? models.first }

    @ObservationIgnored private var login: Task<Void, Never>?
    @ObservationIgnored private var refresh: Task<ChatGPTAPI.Tokens, Error>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var attemptID = UUID()

    init(defaults: UserDefaults = ReviewSession.defaults, api: ChatGPTAPI = ChatGPTAPI(),
         storage: (any ChatGPTAccountStorage)? = ReviewSession.identifier == nil ? ChatGPTKeychain() : nil) {
        self.defaults = defaults
        self.api = api
        #if DEBUG
        if let sample = HandoffSample.current {
            self.storage = sample
            enabled = sample.connected
            if enabled { load() }
            return
        }
        #endif
        self.storage = storage
        enabled = defaults.bool(forKey: Self.setting)
        if enabled { load() }
    }

    func setEnabled(_ value: Bool) {
        guard enabled != value, !signingOut else { return }
        enabled = value
        defaults.set(value, forKey: Self.setting)
        if value { load() }
        else { signOut(all: true) }
    }

    func load() {
        guard enabled else { return }
        notice = nil
        ready = false
        do {
            guard let storage else { notice = ChatGPTError.review.errorDescription; return }
            if let stored = try storage.read() { accounts = stored }
            else { try storage.write(accounts) } // persist the host before opening a browser
            ready = true
            if defaults.bool(forKey: Self.pendingSignOut) { signOut(all: true) }
        } catch { notice = ChatGPTError.keychain.errorDescription }
    }

    private func persist(_ next: ChatGPTAccounts) throws {
        guard let storage else { throw ChatGPTError.review }
        try storage.write(next)
        accounts = next
    }

    func signIn(as id: String? = nil, consent: Bool = false, open: (@MainActor (URL) -> Bool)? = nil) {
        guard enabled, ready, !busy else { return }
        #if DEBUG
        if let sample = storage as? HandoffSample {
            accounts = sample.account
            showWelcome = true
            return
        }
        #endif
        guard ReviewSession.identifier == nil else { return }
        let prior = accounts.saved.first { $0.id == id }
        guard prior?.id == id else { return }
        notice = nil
        signingIn = true
        let current = UUID()
        attemptID = current
        login = Task {
            defer {
                if attemptID == current { signingIn = false; login = nil }
            }
            do {
                let attempt = try ChatGPTAuthorization(host: accounts.host, client: id)
                let grant = try await ChatGPTBrowser(attempt).signIn(hint: prior?.tokens?.idToken, consent: consent, open: open)
                try Task.checkCancellation()
                let tokens = try await api.exchange(grant.fields)
                let existing = accounts.saved.first { $0.id == grant.client }
                let identity = try await api.identity(tokens: tokens, client: grant.client, nonce: attempt.nonce,
                                                      subject: existing?.subject)
                try Task.checkCancellation()
                guard enabled, attemptID == current else { return }
                var next = accounts
                let welcome = tokens.allowed && existing?.introduced != true
                next.update(.init(id: grant.client, subject: identity.sub, email: identity.email, tokens: tokens,
                                  introduced: tokens.allowed || existing?.introduced == true, model: existing?.model))
                next.selected = grant.client
                try persist(next)
                resetWork()
                showWelcome = welcome
            } catch {
                guard !Task.isCancelled, attemptID == current, !(error is CancellationError) else { return }
                let reason = error as? ChatGPTError
                notice = (reason == .signedOut ? ChatGPTError.signIn : reason ?? .signIn).errorDescription
            }
        }
    }

    func cancelSignIn() {
        attemptID = UUID()
        login?.cancel()
        login = nil
        signingIn = false
    }

    func select(_ id: String) {
        guard enabled, !busy, let account = accounts.saved.first(where: { $0.id == id }) else { return }
        guard account.tokens != nil else { return signIn(as: id) }
        guard id != active?.id else { return }
        var next = accounts
        next.selected = id
        do {
            try persist(next)
            resetWork()
            notice = nil
        } catch { notice = ChatGPTError.keychain.errorDescription }
    }

    func chooseModel(_ id: String) {
        guard models.contains(where: { $0.id == id }), var current = active else { return }
        current.model = id
        var next = accounts
        next.update(current)
        do { try persist(next) } catch { notice = ChatGPTError.keychain.errorDescription }
    }

    func signOut(all: Bool = false) {
        guard !signingOut else { return }
        cancelSignIn()
        resetWork()
        showWelcome = false
        notice = nil
        guard ready else {
            if storage != nil {
                defaults.set(true, forKey: Self.pendingSignOut)
                notice = "Sign-out is pending. Unlock this device and turn handoff on to finish."
            }
            return
        }
        var next = accounts
        let removing = next.saved.filter { all || $0.id == next.selected }
        for var account in removing {
            account.tokens = nil
            next.update(account)
        }
        // Keep the selected registration for Continue with ChatGPT. Returning
        // after sign-out reuses the issued client, without a token hint.
        // Stop access immediately even offline. Keep only the refresh tokens
        // needed for bounded revocation attempts.
        accounts = next
        let saved = (try? persist(next)) != nil
        defaults.set(!saved, forKey: Self.pendingSignOut)
        if !saved {
            ready = false
            notice = "Sign-out is pending. Unlock this device and try again."
        }
        let grants = removing.compactMap { account in account.tokens?.refresh.map { (account.id, $0) } }
        guard !grants.isEmpty, ReviewSession.identifier == nil else { return }
        signingOut = true
        Task {
            var confirmed = true
            for (client, token) in grants {
                if !(await api.revoke(client: client, refresh: token)) { confirmed = false }
            }
            if !confirmed && saved {
                notice = "Signed out here. Openlist couldn’t confirm disconnection. Disconnect it in ChatGPT settings."
            }
            signingOut = false
        }
    }

    private func resetWork() {
        generation = UUID()
        refresh?.cancel()
        refresh = nil
        models = []
        cancelHandoffs()
    }

    /// Only one exchange may consume a rotating refresh token. Caller
    /// cancellation stops that handoff, not another task's renewal.
    func access(for client: String) async throws -> String {
        try Task.checkCancellation()
        guard ReviewSession.identifier == nil else { throw ChatGPTError.review }
        guard enabled, ready, let account = active, account.id == client, let tokens = account.tokens else {
            throw ChatGPTError.signedOut
        }
        guard tokens.allowed else { throw ChatGPTError.permission }
        if tokens.expires.timeIntervalSinceNow > 90 { return tokens.access }
        let current = generation
        if refresh == nil {
            refresh = Task {
                defer { if current == generation { refresh = nil } }
                do {
                    let replacement = try await api.refresh(client: client, tokens: tokens)
                    try Task.checkCancellation()
                    guard current == generation, var updated = active, updated.id == client else { throw CancellationError() }
                    updated.tokens = replacement
                    var next = accounts
                    next.update(updated)
                    try persist(next)
                    return replacement
                } catch {
                    if current == generation && error as? ChatGPTError == .signedOut {
                        expire(client)
                    }
                    throw error
                }
            }
        }
        guard let refresh else { throw CancellationError() }
        let renewed = try await refresh.value
        try Task.checkCancellation()
        guard current == generation else { throw CancellationError() }
        guard renewed.allowed else { throw ChatGPTError.permission }
        return renewed.access
    }

    func loadModels() async throws {
        guard models.isEmpty else { return }
        #if DEBUG
        if storage is HandoffSample, connected {
            models = [.init(slug: "sample", display_name: "GPT-6-Luna", visibility: "list")]
            return
        }
        #endif
        guard let id = active?.id else { throw ChatGPTError.signedOut }
        let current = generation
        do {
            let result = try await api.models(bearer: access(for: id))
            try Task.checkCancellation()
            guard generation == current else { throw CancellationError() }
            models = result
        } catch {
            if generation == current && error as? ChatGPTError == .signedOut { expire(id) }
            throw error
        }
    }

    /// Keep a signed-out registration available for a fresh grant. A network
    /// outage or plan limit must never cause a silent account switch.
    private func expire(_ client: String) {
        guard var account = active, account.id == client, account.tokens != nil else { return }
        account.tokens = nil
        accounts.update(account)
        models = []
        notice = ChatGPTError.signedOut.errorDescription
        do { try persist(accounts) }
        catch {
            ready = false
            defaults.set(true, forKey: Self.pendingSignOut)
            notice = ChatGPTError.keychain.errorDescription
        }
    }

    struct Handoff: Identifiable {
        enum State {
            case running
            case result(HandoffReview)
            case failed(ChatGPTError)
        }

        let id = UUID()
        let started = Date.now
        let request: TaskHandoff
        var state: State = .running

        var label: String {
            switch state {
            case .running: request.action.progress
            case .result(let review):
                switch request.action {
                case .checklist: review.result.tasks.count == 1 ? "Review 1 item" : "Review \(review.result.tasks.count) items"
                case .research: "Review research"
                case .enrich: "Review note"
                case .code: "Review code"
                }
            case .failed(.limit): "ChatGPT usage limit"
            case .failed: "Check handoff"
            }
        }
    }

    @discardableResult
    func send(_ work: TaskHandoff, replacing previous: UUID? = nil) -> Bool {
        let taskID = work.taskID
        guard connected, !busy, let client = active?.id, runs[taskID] == nil,
              handoffs[taskID]?.id == previous, work.canSend,
              models.contains(where: { $0.id == work.model }) else { return false }
        let handoff = Handoff(request: work)
        handoffs[taskID] = handoff
        runs[taskID] = Task {
            let state: Handoff.State
            do {
                state = .result(HandoffReview(try await perform(work, client: client)))
            } catch {
                state = .failed(error as? ChatGPTError ?? .unavailable)
            }
            guard !Task.isCancelled, handoffs[taskID]?.id == handoff.id else { return }
            if case .failed(.signedOut) = state { expire(client) }
            handoffs[taskID]?.state = state
            runs[taskID] = nil
        }
        return true
    }

    private func perform(_ work: TaskHandoff, client: String) async throws -> HandoffResult {
        #if DEBUG
        if let sample = storage as? HandoffSample { return try await sample.run(work) }
        #endif
        let bearer = try await access(for: client)
        try Task.checkCancellation()
        switch work.agent {
        case .chatGPT: return try await api.run(work, bearer: bearer)
        case .codex:
            #if os(macOS)
            return try await CodexTaskAgent.run(work, bearer: bearer)
            #else
            throw ChatGPTError.unsupported
            #endif
        }
    }

    func discard(_ handoff: Handoff) {
        let taskID = handoff.request.taskID
        guard handoffs[taskID]?.id == handoff.id else { return }
        runs.removeValue(forKey: taskID)?.cancel()
        handoffs[taskID] = nil
    }

    func cancelHandoffs() {
        for task in runs.values { task.cancel() }
        runs.removeAll()
        handoffs.removeAll()
    }
}

/// Keep unfinished changes with the proposal when the user leaves review.
/// Only an explicit Add ever creates or updates library records.
@MainActor @Observable
final class HandoffReview {
    var result: HandoffResult
    var excluded = Set<Int>()
    var asTasks = false

    init(_ result: HandoffResult) { self.result = result }
}
