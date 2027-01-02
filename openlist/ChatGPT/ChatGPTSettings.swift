//
//  ChatGPTSettings.swift
//  openlist
//

import SwiftUI

struct ChatGPTSettings: View {
    @Bindable var connection: ChatGPTConnection
    var closeTaskSignIn: (() -> Void)?
    @State private var pending: AccountChange?
    #if os(macOS)
    @State private var waitingForKeychain = false
    @Environment(\.nextStyle) private var style
    @State private var introducingPlan = false
    #endif
    @Environment(\.dynamicTypeSize) private var type

    private enum AccountChange: Equatable {
        case disable, signOut, add, reconnect, select(String)
        var label: String {
            switch self {
            case .disable: "Turn off and sign out"
            case .signOut: "Sign out"
            case .add, .select, .reconnect: "Continue"
            }
        }
    }

    private var addingPlan: Bool {
        #if os(macOS)
        connection.accounts.device != nil && (connection.dotAvailable || connection.hasWork)
        #else
        false
        #endif
    }

    private let hint = "Get a draft, a checklist or research with sources. Uses your ChatGPT plan or credits."

    private var automatic: Binding<Bool> {
        Binding(get: { connection.planner.automatic }, set: connection.planner.setAutomatic)
    }

    private var alerts: Binding<Bool> {
        Binding(get: { connection.alertsEnabled }, set: { value in
            Task { await connection.setAlerts(value) }
        })
    }

    private var automaticHint: String {
        #if os(macOS)
        "Shares new titles with ChatGPT using your plan. Skips notes and lists with project suggestions."
        #else
        "Sends the title of each task you add here to ChatGPT using your plan. Notes stay private. You decide what to send next."
        #endif
    }
    private let alertsHint = "Only for work you start. Task details stay private."

    private let planTitle = "You’re using your ChatGPT plan"
    private let planMessage = "Requests use your plan or available credits. Manage usage in ChatGPT settings."

    var body: some View {
        content
            #if os(macOS)
            // Keep the sign-in view mounted until AppKit returns its window's
            // keyboard. Otherwise the first E or Space can act on the task.
            .onChange(of: connection.showWelcome, initial: true) { _, show in introducingPlan = show }
            .sheet(isPresented: $introducingPlan, onDismiss: { connection.showWelcome = false }) {
                VStack(alignment: .leading, spacing: 16) {
                    NXPanelTitle(planTitle)
                    Text(planMessage)
                        .font(.system(size: NXType.body))
                        .foregroundStyle(NX.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Got it") { introducingPlan = false }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(NXPanelButtonStyle(kind: .primary))
                        .accessibilityIdentifier("chatgpt.gotIt")
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(24)
                .frame(width: 430)
                .presentationBackground(NX.card)
                .environment(\.nextStyle, style)
            }
            #else
            .alert(planTitle, isPresented: $connection.showWelcome) {
                Button("Got it") {}
            } message: { Text(planMessage) }
            #endif
            .confirmationDialog(addingPlan && pending == .reconnect ? "Add ChatGPT on this Mac?" : pending == .disable ? "Turn off handoff and sign out of all accounts?" : "Leave this account?",
                                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                                titleVisibility: .visible, presenting: pending) { next in
                Button(next.label, role: addingPlan && next == .reconnect ? nil : .destructive) { perform(next) }
                Button("Cancel", role: .cancel) {}
            } message: { next in
                if addingPlan && next == .reconnect {
                    Text("Your dot and local drafts will stay with this account. Signing out later disconnects both.")
                } else if connection.hasWork {
                    Text("Changing accounts stops active handoffs and removes suggestions, answers and unsaved results.")
                } else {
                    Text("Your tasks and saved results will stay in Openlist.")
                }
            }
    }

    /// Reuse the account's existing permission, cancellation and error
    /// handling. No title check or other request starts on sign-in.
    @ViewBuilder private var content: some View {
        if let closeTaskSignIn {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Ask ChatGPT").font(HandoffStyle.label)
                    Spacer()
                    Button(action: closeTaskSignIn) {
                        Image(systemName: "xmark")
                            .frame(minWidth: HandoffStyle.hit, minHeight: HandoffStyle.hit)
                            .contentShape(.rect)
                    }
                    .handoffPress()
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("chatgpt.close")
                }
                if connection.connected {
                    Label("Connected", systemImage: "checkmark").font(HandoffStyle.body)
                } else if !connection.enabled && !connection.signingOut {
                    explanation("Get a draft, a checklist or research using your ChatGPT plan. Signing in keeps this task private.")
                    signIn
                } else {
                    account
                }
            }
            .foregroundStyle(HandoffStyle.ink)
            .tint(HandoffStyle.ink)
        } else {
            section
        }
    }

    private func change(_ next: AccountChange) {
        let signedIn = connection.accounts.saved.contains { $0.tokens != nil }
        if connection.hasWork || (next == .reconnect && addingPlan) || (next == .disable && signedIn) { pending = next }
        else { perform(next) }
    }

    private func perform(_ next: AccountChange) {
        switch next {
        case .disable: connection.setEnabled(false)
        case .signOut: connection.signOut()
        case .add: connection.signIn()
        case .select(let id): connection.select(id)
        case .reconnect:
            if connection.enabled { connection.signIn(as: connection.active?.id, consent: !connection.connected) }
            else { connection.connect() }
        }
    }

    @ViewBuilder private var section: some View {
        #if os(macOS)
        Group {
            let invite = !connection.enabled && !connection.signingOut
            if invite {
                NXSettingRow(label: "ChatGPT", hint: "Drafts and research use your plan or credits.") {
                    Button("Sign in…") { change(.reconnect) }
                        .accessibilityLabel("Sign in to ChatGPT")
                        .accessibilityIdentifier("chatgpt.continue")
                        .disabled(connection.busy)
                }
                .accessibilityIdentifier("settings.chatgpt")
            }
            if !invite || connection.notice != nil {
                NXSettingLine { account }
            }
            if connection.connected {
                NXSettingToggle(label: "Suggest help on new tasks", hint: automaticHint, isOn: automatic)
                    .accessibilityIdentifier("settings.handoffSuggestions")
            } else if connection.enabled && !connection.busy && connection.accounts.device == nil {
                NXSettingRow(label: "Use ChatGPT") {
                    Button("Turn off") { change(.disable) }
                }
            }
        }
        #else
        SettingsCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("ChatGPT").font(HandoffStyle.label).accessibilityAddTraits(.isHeader)
                if !connection.enabled && !connection.signingOut {
                    explanation(hint)
                    signIn
                }
                if connection.enabled || connection.notice != nil || connection.signingOut {
                    account
                }
                if connection.enabled && !connection.connected && !connection.busy {
                    Button("Turn off ChatGPT") { change(.disable) }
                        .accessibilityIdentifier("chatgpt.disable")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            if connection.connected {
                SettingsSwitchLine("Suggest help on new tasks", symbol: "text.magnifyingglass",
                                   identifier: "settings.handoffSuggestions", isOn: automatic)
                    .overlay(alignment: .top) { Divider() }
                explanation(automaticHint).padding(.horizontal, 16).padding(.bottom, 14)
                SettingsSwitchLine("Notify me about questions and results", symbol: "bell.badge",
                                   identifier: "settings.handoffAlerts", isOn: alerts)
                    .overlay(alignment: .top) { Divider() }
                explanation(alertsHint).padding(.horizontal, 16).padding(.bottom, 14)
            }
        }
        #endif
    }

    private var account: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let notice = connection.notice {
                Text(notice)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("chatgpt.notice")
                if !connection.ready, connection.enabled, ReviewSession.identifier == nil {
                    Button("Try again") { connection.load() }
                }
            }
            if connection.opening {
                #if os(macOS)
                ProgressView(waitingForKeychain ? "Check for a Keychain prompt on this Mac." : "Opening your account…")
                    .controlSize(.small)
                    .task {
                        waitingForKeychain = false
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled { waitingForKeychain = true }
                    }
                #else
                ProgressView("Opening your account…").controlSize(.small)
                #endif
            } else if connection.signingOut {
                ProgressView("Signing out…").controlSize(.small)
            } else if connection.signingIn {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Complete sign-in in your browser.")
                    Spacer(minLength: 0)
                    Button("Cancel", action: connection.cancelSignIn)
                }
            } else if connection.enabled, connection.ready {
                if connection.connected {
                    let layout = type.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        accounts
                        if !type.isAccessibilitySize { Spacer(minLength: 0) }
                        Link(destination: ChatGPTAPI.usage) {
                            Label("Manage usage", systemImage: "arrow.up.right")
                                .labelStyle(.titleOnly)
                                .font(HandoffStyle.label)
                                .frame(minHeight: HandoffStyle.hit)
                        }
                        .handoffPress()
                        .accessibilityHint("Opens usage limits in ChatGPT.")
                        .accessibilityIdentifier("chatgpt.usage")
                    }
                } else {
                    if connection.active != nil { accounts }
                    let message = connection.active?.tokens == nil
                        ? "You choose what to share. Handoffs and optional suggestions use your plan or available credits."
                        : "You’re signed in. Allow Openlist to use your ChatGPT plan to send tasks."
                    #if os(macOS)
                    HStack(spacing: 16) {
                        explanation(message)
                        signIn.fixedSize()
                    }
                    #else
                    explanation(message)
                    signIn
                    #endif
                }
            }
        }
        .font(HandoffStyle.body)
        .foregroundStyle(HandoffStyle.ink)
        .tint(HandoffStyle.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func explanation(_ message: String) -> some View {
        Text(message)
            .font(HandoffStyle.meta)
            .foregroundStyle(HandoffStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var signIn: some View {
        Button("Continue with ChatGPT") {
            change(.reconnect)
        }
            .buttonStyle(HandoffPrimary())
            .accessibilityIdentifier("chatgpt.continue")
    }

    private var accounts: some View {
        Menu {
            ForEach(connection.accounts.saved) { account in
                Button {
                    if connection.active?.id != account.id || account.tokens == nil { change(.select(account.id)) }
                } label: {
                    if connection.active?.id == account.id {
                        Label(connection.accounts.label(account), systemImage: "checkmark")
                    } else { Text(verbatim: connection.accounts.label(account)) }
                }
            }
            Divider()
            Button("Add account…") { change(.add) }
            if connection.active?.tokens != nil {
                Button("Sign in again…") { change(.reconnect) }
                Button("Sign out", role: .destructive) { change(.signOut) }
                Button("Turn off ChatGPT…", role: .destructive) { change(.disable) }
                    .accessibilityIdentifier("chatgpt.disable")
            }
        } label: {
            if let account = connection.active {
                HStack(spacing: 9) {
                    Image(systemName: "person.crop.circle").font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: connection.accounts.label(account))
                            .font(HandoffStyle.label)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(connection.connected ? "Using ChatGPT plan" : account.tokens == nil ? "Signed out" : "Permission needed")
                            .font(HandoffStyle.meta)
                            .foregroundStyle(HandoffStyle.muted)
                    }
                    Image(systemName: "chevron.down").font(HandoffStyle.meta)
                }
                .frame(minHeight: HandoffStyle.hit)
                .contentShape(.rect)
            }
        }
        #if os(macOS)
        .menuIndicator(.hidden)
        .menuStyle(.button)
        #endif
        .handoffPress()
        .accessibilityIdentifier("chatgpt.accounts")
        .accessibilityHint("Switch accounts or sign out")
    }
}
