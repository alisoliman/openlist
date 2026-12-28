//
//  ChatGPTSettings.swift
//  openlist
//

import SwiftUI

struct ChatGPTSettings: View {
    @Bindable var connection: ChatGPTConnection
    @State private var pending: AccountChange?
    #if os(macOS)
    @Environment(AppEnvironment.self) private var env
    @State private var waitingForKeychain = false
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

    private var enabled: Binding<Bool> {
        Binding(get: { connection.enabled }, set: { value in
            if value { connection.setEnabled(true) } else { change(.disable) }
        })
    }

    private var hint: String {
        connection.connected
        ? "Research, checklists and drafts with your ChatGPT plan."
        : "Research a question, make a list or draft a note with your ChatGPT plan."
    }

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
        "Shares new task titles with ChatGPT. Skips notes and lists with project suggestions."
        #else
        "Sends the title of each task you add here to ChatGPT using your plan. Notes stay private. You decide what to send next."
        #endif
    }
    private let alertsHint = "Private alerts for questions and results."

    var body: some View {
        section
            .alert("You’re using your ChatGPT plan", isPresented: $connection.showWelcome) {
                Button("Got it") {}
            } message: {
                Text("Handoffs use your plan or available credits. You can set limits in ChatGPT settings. Open a task and choose Hand off to get started.")
            }
            .confirmationDialog(pending == .disable ? "Turn off handoff and sign out of all accounts?" : "Leave this account?",
                                isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                                titleVisibility: .visible, presenting: pending) { next in
                Button(next.label, role: .destructive) { perform(next) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                if connection.hasWork {
                    Text("Changing accounts stops active handoffs and removes suggestions, answers and unsaved results.")
                } else {
                    Text("Your tasks and saved results will stay in Openlist.")
                }
            }
    }

    private func change(_ next: AccountChange) {
        let signedIn = connection.accounts.saved.contains { $0.tokens != nil }
        if connection.hasWork || (next == .disable && signedIn) { pending = next }
        else { perform(next) }
    }

    private func perform(_ next: AccountChange) {
        switch next {
        case .disable: connection.setEnabled(false)
        case .signOut: connection.signOut()
        case .add: connection.signIn()
        case .select(let id): connection.select(id)
        case .reconnect: connection.signIn(as: connection.active?.id, consent: !connection.connected)
        }
    }

    @ViewBuilder private var section: some View {
        #if os(macOS)
        NXSettingsGroup(title: "Drafts") {
            NXSettingToggle(label: "ChatGPT", hint: hint, isOn: enabled)
                .accessibilityIdentifier("settings.chatgpt")
                .disabled(connection.signingOut)
            if connection.enabled || connection.notice != nil || connection.signingOut {
                NXSettingLine { account }
            }
            if connection.connected {
                if CodexTaskAgent.installed || connection.codexDraftsEnabled {
                    NXSettingToggle(label: "Codex draft",
                                    hint: CodexTaskAgent.installed ? "Uses this ChatGPT account without access to your project." : "Install Codex or ChatGPT on this Mac.",
                                    isOn: Binding(get: { connection.codexDraftsEnabled }, set: { on in
                                        connection.codexDraftsEnabled = on
                                        if !on { env.settings.clearDraftDefault(for: .codex) }
                                    }))
                        .disabled(!CodexTaskAgent.installed && !connection.codexDraftsEnabled)
                        .accessibilityIdentifier("settings.codexDrafts")
                }
                NXSettingToggle(label: "Suggest handoffs on new tasks", hint: automaticHint, isOn: automatic)
                    .accessibilityIdentifier("settings.handoffSuggestions")
                NXSettingToggle(label: "ChatGPT and dot alerts", hint: alertsHint, isOn: alerts)
                    .accessibilityIdentifier("settings.handoffAlerts")
            }
        }
        #else
        SettingsCard {
            SettingsSwitchLine("ChatGPT handoff · Beta", symbol: "paperplane", identifier: "settings.chatgpt", isOn: enabled)
                .disabled(connection.signingOut)
            Text(hint)
                .font(HandoffStyle.meta)
                .foregroundStyle(HandoffStyle.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            if connection.enabled || connection.notice != nil || connection.signingOut {
                account
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .overlay(alignment: .top) { Divider() }
            }
            if connection.connected {
                SettingsSwitchLine("Suggest handoffs on new tasks", symbol: "text.magnifyingglass",
                                   identifier: "settings.handoffSuggestions", isOn: automatic)
                    .overlay(alignment: .top) { Divider() }
                explanation(automaticHint).padding(.horizontal, 16).padding(.bottom, 14)
                SettingsSwitchLine("Handoff notifications", symbol: "bell.badge",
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
        Button("Continue with ChatGPT") { change(.reconnect) }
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
                        Text(connection.connected ? "Connected" : account.tokens == nil ? "Signed out" : "Permission needed")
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
