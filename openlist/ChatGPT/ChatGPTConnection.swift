//
//  ChatGPTConnection.swift
//  openlist
//

import Foundation
import Observation

@MainActor @Observable
final class ChatGPTConnection {
    static let setting = "chatgpt.handoff.enabled"
    #if os(macOS)
    private static let deviceSetting = "openlist.dot.onDevice"
    private static let codexDraftSetting = "chatgpt.handoff.codexDrafts"
    var codexDraftsEnabled: Bool {
        didSet { defaults.set(codexDraftsEnabled, forKey: Self.codexDraftSetting) }
    }
    #endif
    private static let pendingSignOut = "chatgpt.handoff.signOutPending"
    private let defaults: UserDefaults
    let storage: (any ChatGPTAccountStorage)?
    let api: ChatGPTAPI
    private(set) var enabled: Bool
    private(set) var accounts = ChatGPTAccounts()
    var notice: String?
    private(set) var signingIn = false
    private(set) var signingOut = false
    private(set) var ready = false
    private(set) var opening = false
    @ObservationIgnored var whenOpened: (() -> Void)?
    @ObservationIgnored var reconcileWorkspace: (() -> Void)?
    private(set) var models = [ChatGPTAPI.Model]()
    var handoffs = [UUID: Handoff]()
    var recent: [HandoffReceipt] = []
    @ObservationIgnored let reviewBackups = NSHashTable<ReviewBackup>.weakObjects()
    @ObservationIgnored private(set) lazy var planner = HandoffPlanner(connection: self)
    @ObservationIgnored var journal: HandoffJournal?
    @ObservationIgnored var draftSave: Task<Void, Never>?
    @ObservationIgnored var onAttention: ((Handoff) -> Void)?
    @ObservationIgnored var onWithdraw: ((UUID) -> Void)?
    @ObservationIgnored var onDotChange: (() -> Void)?
    @ObservationIgnored var onActivityChange: (() -> Void)?
    @ObservationIgnored var currentTask: ((TaskHandoff) -> Bool)?
    var dotAvailable = false
    var dotSubscribed = false
    var workspaceNotice: String?
    struct Banner: Identifiable {
        let id: UUID
        let text: String
        let taskID: UUID?
    }
    var banner: Banner?
    @ObservationIgnored var viewingHandoffs = false
    @ObservationIgnored var visibleTaskID: UUID?
    var revealTaskID: UUID?
    var hasWork: Bool { !handoffs.isEmpty || !planner.entries.isEmpty }
    var showsHandoffs: Bool { canDraft || (enabled || draftAccount != nil) && (hasWork || !recent.isEmpty) }
    var canDraft: Bool { connected || dotAvailable && draftAccount != nil }

    /// Direct model access always requires a grant. A Mac with just My dot
    /// can still own a local, encrypted queue and review drafts.
    var draftAccount: ChatGPTAccounts.Account? {
        if connected { return active }
        #if os(macOS)
        guard ready, !signingOut, !defaults.bool(forKey: Self.pendingSignOut) else { return nil }
        return accounts.device
        #else
        return nil
        #endif
    }
    @ObservationIgnored private var runs = [UUID: Task<Void, Never>]()
    var showWelcome = false
    var busy: Bool { opening || signingIn || signingOut }
    var active: ChatGPTAccounts.Account? { accounts.active }
    var connected: Bool { enabled && ready && active?.tokens?.allowed == true && !defaults.bool(forKey: Self.pendingSignOut) }
    /// Only inside a task's More menu. Explicitly turning the feature
    /// off removes this invitation, leaving Settings as the way back in.
    var offersTaskSignIn: Bool {
        storage != nil && !canDraft && !signingOut && !hasWork &&
            (enabled || defaults.object(forKey: Self.setting) == nil)
    }

    var selectedModel: ChatGPTAPI.Model? { models.first { $0.id == active?.model } ?? models.first }

    @ObservationIgnored private var login: Task<Void, Never>?
    @ObservationIgnored private var refresh: Task<ChatGPTAPI.Tokens, Error>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var attemptID = UUID()

    init(defaults: UserDefaults = ReviewSession.defaults, api: ChatGPTAPI = ChatGPTAPI(),
         journal: HandoffJournal? = nil, storage: (any ChatGPTAccountStorage)? = ReviewSession.identifier == nil ? ChatGPTKeychain() : nil) {
        self.defaults = defaults
        #if os(macOS)
        codexDraftsEnabled = defaults.bool(forKey: Self.codexDraftSetting)
        #endif
        self.api = api
        self.journal = journal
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
        if shouldOpen { load() }
    }

    private var shouldOpen: Bool {
        #if os(macOS)
        enabled || defaults.bool(forKey: Self.deviceSetting)
        #else
        enabled
        #endif
    }

    @ObservationIgnored private var connectingOnOpen = false

    /// A single, explicit click can enable the account and begin OAuth.
    /// Normal launches, unlock retries and restored accounts never open a browser.
    func connect() {
        guard !enabled, !busy else { return }
        connectingOnOpen = true
        setEnabled(true)
        if !opening { connectingOnOpen = false }
    }

    func setEnabled(_ value: Bool) {
        guard enabled != value, !signingOut else { return }
        enabled = value
        defaults.set(value, forKey: Self.setting)
        if value, ready, draftAccount != nil {
            if connectingOnOpen { signIn(as: active?.id, consent: true) }
        } else if value { load() }
        else { connectingOnOpen = false; signOut(all: true) }
    }

    func load() {
        guard shouldOpen, !opening else { return }
        notice = nil
        ready = false
        guard let storage else { notice = ChatGPTError.review.errorDescription; return }
        if let deferred = storage as? any ChatGPTDeferredStorage {
            opening = true
            let initial = accounts
            Task { [weak self] in
                do { self?.finishOpening(try await deferred.open(orCreate: initial)) }
                catch { self?.finishOpening(nil) }
            }
            return
        }
        do {
            if let stored = try storage.read() { finishOpening(stored) }
            else {
                try storage.write(accounts)
                finishOpening(accounts)
            }
        } catch { finishOpening(nil) }
    }

    private func finishOpening(_ value: ChatGPTAccounts?) {
        opening = false
        let connect = connectingOnOpen
        connectingOnOpen = false
        defer {
            let completion = whenOpened
            whenOpened = nil
            completion?()
        }
        guard let value else {
            notice = ChatGPTError.keychain.errorDescription
            return
        }
        accounts = value
        ready = true
        if !shouldOpen || defaults.bool(forKey: Self.pendingSignOut) { signOut(all: true) }
        else if draftAccount != nil { openWorkspace() }
        else if connect { signIn(as: active?.id, consent: true) }
    }

    func persist(_ next: ChatGPTAccounts) throws {
        guard let storage else { throw ChatGPTError.review }
        try storage.write(next)
        accounts = next
        #if os(macOS)
        defaults.set(next.device != nil, forKey: Self.deviceSetting)
        #endif
    }

    #if os(macOS)
    /// Only called after the user chooses Connect or manual pickup. This
    /// neither signs in nor enables suggestions. Never reuse a stale grant.
    func prepareDotWorkspace() async throws {
        if draftAccount != nil { return }
        guard !busy, !hasWork, !defaults.bool(forKey: Self.pendingSignOut),
              let storage, ReviewSession.identifier == nil else { throw ChatGPTError.keychain }
        opening = true
        defer { opening = false }
        var next = accounts
        if !ready {
            if let deferred = storage as? any ChatGPTDeferredStorage {
                next = try await deferred.open(orCreate: next)
            } else if let saved = try storage.read() { next = saved }
        }
        try Task.checkCancellation()
        guard !hasWork, !defaults.bool(forKey: Self.pendingSignOut),
              next.active?.tokens == nil, next.device == nil else { throw ChatGPTError.keychain }
        next.device = .init(id: next.host, subject: "", email: nil, tokens: nil)
        try persist(next)
        ready = true
        notice = nil
    }
    #endif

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
                let welcome = tokens.allowed && existing?.introduced != true
                let account = ChatGPTAccounts.Account(id: grant.client, subject: identity.sub, email: identity.email,
                    tokens: tokens, introduced: tokens.allowed || existing?.introduced == true, model: existing?.model)
                try activate(account)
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
        do {
            try activate(account)
            notice = nil
        } catch { notice = ChatGPTError.keychain.errorDescription }
    }

    /// Adding the first authorized plan to this Mac keeps local work in
    /// place. Switching between two ChatGPT accounts still clears the queue.
    func activate(_ selected: ChatGPTAccounts.Account) throws {
        var next = accounts
        next.selected = selected.id
        #if os(macOS)
        if let device = accounts.device {
            var account = selected
            if selected.tokens?.allowed == true {
                account.workspaceKey = device.workspaceKey
                account.journalOwner = device.id
                account.dotToken = device.dotToken
                account.dotSite = device.dotSite
                account.handoffAlerts = device.handoffAlerts
                next.device = nil
            }
            next.update(account)
            try persist(next)
            onDotChange?()
            return
        }
        #endif
        next.update(selected)
        try persist(next)
        resetWork()
        if connected { openWorkspace() }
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
            account.workspaceKey = nil
            account.journalOwner = nil
            account.suggestHandoffs = nil
            account.handoffAlerts = nil
            account.dotToken = nil
            next.update(account)
        }
        // Keep the selected registration for Continue with ChatGPT. Returning
        // after sign-out reuses the issued client, without a token hint.
        // Stop access immediately even offline. Keep only the refresh tokens
        // needed for bounded revocation attempts.
        accounts = next
        onDotChange?()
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
        account.suggestHandoffs = nil
        account.dotToken = nil
        accounts.update(account)
        onDotChange?()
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
            case questions(HandoffProposal)
            case failed(ChatGPTError)
        }

        enum DotStage: String, Codable, Sendable {
            case queued, notified, claimed, retry
        }
        let id: UUID
        let started: Date
        let request: TaskHandoff
        var dot: DotStage?
        #if os(macOS)
        var pickupID: UUID?
        var conversation: DotConversation?
        var dotInput: DotInput?
        #endif
        init(id: UUID = UUID(), started: Date = .now, request: TaskHandoff) {
            self.id = id
            self.started = started
            self.request = request
            if request.agent == .dot {
                dot = .queued
                #if os(macOS)
                dotInput = DotInput()
                #endif
            }
        }

        var state: State = .running
        var stage: TaskHandoff.Stage = .contacting
        var sentBrief: HandoffJournal.Brief?
        var changes = [String]()
        var previous: HandoffReview.Version?

        var canRestore: Bool {
            #if os(macOS)
            previous != nil || conversation?.previous != nil
            #else
            previous != nil
            #endif
        }

        var inProgress: Bool {
            if case .running = state { return true }
            return false
        }

        /// A missed wake-up leaves a claimable request, but the next
        /// step is the person's. Keep it visible until a claim or retry.
        var needsAttention: Bool { !inProgress || dot == .retry }

        /// Waiting for pickup takes the task off Today without suggesting
        /// that somebody is already doing the work.
        var isWorking: Bool { inProgress && (dot == nil || dot == .claimed) }

        var canReopenPlan: Bool {
            inProgress && request.agent == .chatGPT && sentBrief != nil && !canRestore
        }

        var runningLabel: String {
            #if os(macOS)
            if let conversation, !conversation.updates.isEmpty, inProgress {
                switch dot {
                case .queued: return "Update queued for my dot"
                case .notified: return "Update sent to my dot"
                case .claimed: return "My dot has the update"
                case .retry, nil: break
                }
            }
            #endif
            return dot == nil ? "\(request.agent.rawValue) · \(label)" : label
        }

        var label: String {
            switch state {
            case .running:
                switch dot {
                case .queued: "Waiting for my dot"
                case .notified: "Sent to my dot"
                case .claimed: "My dot is working"
                case .retry: "Couldn’t reach my dot"
                case nil:
                    switch stage {
                    case .contacting: "Connecting…"
                    case .working: request.action == .research ? "Reviewing the request…" : request.action.progress
                    case .searching: "Searching the web…"
                    case .drafting: request.action == .research ? "Writing findings…" : request.action.progress
                    }
                }
            case .questions: "My dot has a question"
            case .result(let review):
                switch request.action {
                case .checklist: review.checklistLabel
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
    func send(_ work: TaskHandoff, replacing previous: UUID? = nil, brief: HandoffProposal? = nil) -> Bool {
        #if os(macOS)
        guard work.agent != .codex || codexDraftsEnabled && CodexTaskAgent.installed else { return false }
        #else
        guard work.agent != .codex else { return false }
        #endif
        let taskID = work.taskID
        guard !busy, let client = draftAccount?.id, runs[taskID] == nil,
              handoffs[taskID]?.id == previous, work.canSend,
              currentTask?(work) != false,
              work.agent == .dot ? dotAvailable : connected && models.contains(where: { $0.id == work.model }) else { return false }
        var next = Handoff(request: work)
        if let brief {
            guard brief.taskID == work.taskID, brief.listID == work.listID, brief.title == work.title,
                  brief.canSend, brief.instructions == work.instructions, brief.plan.intent.action == work.action else { return false }
            next.sentBrief = HandoffJournal.Brief(brief)
        }
        #if os(macOS)
        // Only the response to this dot's own questions continues its context.
        // A fresh request, even for the same task, starts from scratch.
        if let current = handoffs[taskID], case .questions(let asked) = current.state {
            guard work.agent == .dot, current.request.agent == .dot,
                  work.title == current.request.title, work.listID == current.request.listID,
                  work.action == current.request.action, currentTask?(current.request) == true,
                  work.instructions == asked.instructions, asked.canSend,
                  current.conversation?.fits(work) != false else { return false }
            next.conversation = current.conversation
            next.dotInput = current.dotInput
        }
        #endif
        start(next, client: client)
        return true
    }

    /// Direct requests cannot be amended mid-stream. Cancel locally, keep
    /// the approved answers and require another explicit send. A result
    /// that won the race must stay available for review.
    @discardableResult
    func stopAndEdit(_ job: Handoff) -> Bool {
        let id = job.request.taskID
        guard connected, !busy, let current = handoffs[id], current.id == job.id,
              current.canReopenPlan, currentTask?(current.request) == true,
              let plan = try? current.sentBrief?.restored(),
              plan.taskID == id, plan.listID == current.request.listID, plan.title == current.request.title else { return false }
        planner.reopen(plan)
        discard(current)
        return true
    }

    /// Keep a single reversible version. The new turn has the same owner,
    /// destination and action. Its payload is assembled when the user sends.
    @discardableResult
    func refine(_ job: Handoff, change: String) -> Bool {
        let words = change.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = job.request.taskID
        guard connected, !busy, let client = active?.id, runs[id] == nil,
              let current = handoffs[id], current.id == job.id, current.request.agent == .chatGPT,
              case .result(let review) = current.state, currentTask?(current.request) == true else { return false }
        let revision = TaskHandoff.Revision(draft: review.revisionText, requests: current.changes + [words])
        guard revision.fits(current.request) else { return false }
        var next = Handoff(request: current.request)
        next.sentBrief = current.sentBrief
        next.previous = HandoffReview.Version(review, started: current.started)
        next.changes = revision.requests
        start(next, client: client, revision: revision)
        return true
    }

    @discardableResult
    func restoreDraft(_ job: Handoff) -> Bool {
        let id = job.request.taskID
        guard let current = handoffs[id], current.id == job.id else { return false }
        #if os(macOS)
        if current.dot != nil { return DotInbox(connection: self).restorePrevious(current) }
        #endif
        guard let previous = current.previous, current.request.agent == .chatGPT else { return false }
        runs.removeValue(forKey: id)?.cancel()
        var restored = Handoff(started: previous.started, request: current.request)
        restored.sentBrief = current.sentBrief
        restored.changes = Array(current.changes.dropLast())
        restored.state = .result(previous.review())
        install(restored)
        return true
    }

    private func start(_ handoff: Handoff, client: String, revision: TaskHandoff.Revision? = nil) {
        let work = handoff.request
        let taskID = work.taskID
        install(handoff)
        if work.agent == .dot { return }
        runs[taskID] = Task { [self] in
            let state: Handoff.State
            do {
                let report: TaskHandoff.Report = { [weak self] stage in
                    guard let self, handoffs[taskID]?.id == handoff.id, !Task.isCancelled else { return }
                    handoffs[taskID]?.stage = stage
                }
                let draft = try await perform(work, client: client, revision: revision, progress: report)
                state = .result(handoff.review(of: draft))
            } catch {
                state = .failed(error as? ChatGPTError ?? .unavailable)
            }
            guard !Task.isCancelled, handoffs[taskID]?.id == handoff.id else { return }
            if case .failed(.signedOut) = state { expire(client) }
            runs[taskID] = nil
            receive(handoff, state: state)
        }
    }

    private func perform(_ work: TaskHandoff, client: String, revision: TaskHandoff.Revision?,
                         progress: @escaping TaskHandoff.Report) async throws -> HandoffDraft {
        try Task.checkCancellation()
        #if DEBUG
        if let sample = storage as? HandoffSample {
            progress(work.action == .research ? .searching : .working)
            return try await sample.run(work, revision: revision)
        }
        #endif
        guard work.agent != .dot else { throw ChatGPTError.unsupported }
        let bearer = try await access(for: client)
        try Task.checkCancellation()
        switch work.agent {
        case .chatGPT: return try await api.run(work, bearer: bearer, revision: revision, progress: progress)
        case .dot: throw ChatGPTError.unsupported
        case .codex:
            #if os(macOS)
            return try await CodexTaskAgent.run(work, bearer: bearer, progress: progress)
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
        withdraw(handoff.id)
        checkpoint()
        if handoff.dot != nil { onDotChange?() }
    }

    func cancelHandoffs() {
        for task in runs.values { task.cancel() }
        runs.removeAll()
        for job in handoffs.values { withdraw(job.id) }
        handoffs.removeAll()
        planner.clear()
        forgetReviewBackups()
        recent.removeAll()
        revealTaskID = nil
        banner = nil
        draftSave?.cancel()
        do { try journal?.clear() }
        catch { workspaceNotice = "Couldn’t remove the saved handoffs on this device." }
        onDotChange?()
    }
}

/// Keep unfinished changes with the proposal when the user leaves review.
/// Only an explicit Add ever creates or updates library records.
@MainActor @Observable
final class HandoffReview {
    @ObservationIgnored var changed: (() -> Void)?
    var result: HandoffDraft { didSet { changed?() } }
    var excluded = Set<Int>() { didSet { changed?() } }
    var asTasks = false { didSet { changed?() } }
    /// Shared by the task and full review. Unsent words stay in memory
    /// for this version only, never in the journal or the task note.
    var pendingChange = ""

    init(_ result: HandoffDraft) { self.result = result }

    /// Changes use the visible content only. Source metadata, private
    /// notes, unchecked checklist items and dropped options stay local.
    var revisionText: String {
        if !result.tasks.isEmpty { return result.titles(excluding: excluded).joined(separator: "\n") }
        if result.selection.isEmpty { return result.editableNote }
        return result.findings?.shortlist(result.selection, sourceCount: result.sources.count)?.text ?? ""
    }

    struct Version: Codable {
        let started: Date
        let result: HandoffDraft
        let excluded: Set<Int>
        let asTasks: Bool

        init(_ review: HandoffReview, started: Date) {
            self.started = started
            result = review.result
            excluded = review.excluded
            asTasks = review.asTasks
        }

        func review() -> HandoffReview {
            let copy = HandoffReview(result)
            copy.excluded = excluded
            copy.asTasks = asTasks
            return copy
        }
    }

    var checklistLabel: String {
        let count = result.tasks.count
        guard excluded.isEmpty else { return "\(result.titles(excluding: excluded).count) of \(count) selected" }
        return count == 1 ? "Review 1 item" : "Review \(count) items"
    }

    var preview: String {
        let text: String
        if result.tasks.isEmpty {
            text = result.findings?.summary(selecting: result.selection) ?? result.note
        } else {
            let included = result.titles(excluding: excluded)
            text = included.isEmpty ? "Choose which items to keep." : included.prefix(3).joined(separator: " · ")
        }
        let excerpt = text.prefix(220).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.dropFirst(220).isEmpty ? excerpt : excerpt + "…"
    }
}
