//
//  NextDotSettings.swift
//  openlist
//

import AppKit
import SwiftUI

struct NXDotPickup: View {
    @Environment(AppEnvironment.self) private var env
    let job: ChatGPTConnection.Handoff
    var compact = false
    @State private var copiedID: UUID?
    private var copied: Bool { copiedID == job.id }

    var body: some View {
        Button {
            guard let request = DotInbox(connection: env.chatGPT).pickupRequest(job) else { return }
            let board = NSPasteboard.general
            board.prepareForNewContents(with: .currentHostOnly)
            copiedID = board.setString(request, forType: .string) ? job.id : nil
        } label: {
            if compact {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .frame(width: 28, height: 36).contentShape(.rect)
            } else {
                Label(copied ? "Copied for your dot" : "Copy pickup request", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(HandoffStyle.label)
            }
        }
        .handoffPress()
        .accessibilityLabel(copied ? "Request copied. Paste in your dot’s chat." : "Copy pickup request")
        .help(copied ? "Paste in your dot’s chat." : "Copy the handoff ID and pickup instructions for your dot’s chat.")
        .accessibilityIdentifier("handoff.copyPickup")
        .task(id: copiedID) {
            guard copiedID != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { copiedID = nil }
        }
    }
}

/// Renewal belongs to the task that needs it. Keep this presentation
/// on a stable parent so the work stays put through a change of status.
/// Opening the guide never starts the tunnel or submits a draft.
struct NXDotPickupGuide: ViewModifier {
    @Environment(AppEnvironment.self) private var env
    @Binding var showing: Bool

    func body(content: Content) -> some View {
        #if canImport(OpenlistMCP)
        content
            .sheet(isPresented: $showing) {
                NXDotAutomaticSetup(service: env.dotHandoffs, subscribed: env.chatGPT.dotSubscribed)
                    .environment(\.nextStyle, env.workbench.style)
                    .tint(env.workbench.style.controlTint)
                    .presentationBackground(NX.card)
            }
            .onChange(of: env.chatGPT.active?.id) { _, _ in showing = false }
            .onChange(of: env.dotHandoffs.enabled) { _, enabled in
                if !enabled { showing = false }
            }
        #else
        content
        #endif
    }
}

#if canImport(OpenlistMCP)
struct NXDotSettings: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @State private var stopping = false
    @State private var showingSetup = false
    @State private var showingLocal = false
    private var service: DotMCPService { env.dotHandoffs }

    var body: some View {
        NXSettingsGroup(title: "") {
            NXSettingToggle(label: "Private queue on this Mac",
                            hint: "Only tasks you send to My dot are available here. Connect ChatGPT Desktop or a private tunnel.",
                            isOn: Binding(get: { service.enabled }, set: { value in
                                if !value && service.hasAssignments { stopping = true }
                                else { setEnabled(value) }
                            }))
                .disabled(ReviewSession.identifier != nil)
                .accessibilityIdentifier("settings.dotHandoffs")
            if service.enabled {
                switch service.status {
                case .off, .starting:
                    NXSettingRow(label: "Private queue") { NXSettingStatus(text: "Starting…") }
                case .unavailable:
                    NXSettingRow(label: "Couldn’t open the queue", hint: "Check that another copy of Openlist isn’t using this port.",
                                 hintColor: NX.redText) { Button("Try Again") { service.retry() } }
                case .running:
                    if configured { automaticPickup }
                    NXSettingRow(label: "On-demand pickup", hint: localHint) {
                        Button(showingLocal ? "Hide setup" : "Local setup…") { showingLocal.toggle() }
                            .accessibilityIdentifier("settings.dotLocalSetup")
                        Menu("Copy configuration", systemImage: "ellipsis") {
                            Button("ChatGPT Desktop / Codex · TOML") { _ = copy(.codex) }
                                .accessibilityIdentifier("settings.dotCodex")
                            Button("Other clients · JSON") { _ = copy(.json) }
                                .accessibilityIdentifier("settings.dotJSON")
                            Divider()
                            Text("Contains a private key. Keep out of chat.")
                        }
                        .labelStyle(.iconOnly)
                        .help("Copy configuration for another client. Keep it out of chat.")
                        .fixedSize()
                        .accessibilityIdentifier("settings.dotConfig")
                    }
                    if showingLocal { NXDotLocalSetup(copy: copy).transition(.opacity) }
                    if !configured { automaticPickup }
                }
            }
        }
        .animation(NXMotion.state(style), value: showingLocal)
        .onChange(of: service.enabled) { _, enabled in
            if !enabled { showingLocal = false }
        }
        .onChange(of: env.chatGPT.active?.id) { _, _ in showingLocal = false }
        .modifier(NXDotPickupGuide(showing: $showingSetup))
        .sheet(isPresented: $stopping) {
            NXConfirmationSheet(title: "Disconnect your dot?",
                                message: "Your dot won’t be able to pick up requests or return work. You can still review drafts already here.",
                                confirm: "Disconnect") { setEnabled(false) }
        }
    }

    private var configured: Bool {
        service.pickup.configured || env.chatGPT.dotSubscribed || service.pickup.phase == .failed
    }

    private var automaticPickup: some View {
        NXSettingRow(label: "Automatic pickup", hint: pickupHint,
                     hintColor: service.pickup.phase == .failed ? NX.redText : NX.textSecondary) {
            Button(pickupAction) { showingSetup = true }
                .accessibilityIdentifier("settings.dotGuide")
        }
    }

    private var localHint: String {
        guard let date = service.lastCatalogRead else { return "Add Openlist Handoffs to ChatGPT Desktop once. No tunnel needed." }
        return "A client requested the handoff tools on \(date.formatted(date: .abbreviated, time: .shortened))."
    }

    private func setEnabled(_ value: Bool) {
        service.setEnabled(value)
        if !value, !service.enabled { env.settings.clearDraftDefault(for: .dot) }
    }

    private var pickupHint: String {
        let pickup = service.pickup
        if let notice = pickup.notice { return notice }
        if pickup.phase == .opening { return "Connecting…" }
        if env.chatGPT.dotSubscribed {
            if let end = service.subscriptionEnd {
                return "Subscribed until \(end.formatted(date: .abbreviated, time: .shortened)). Keep Openlist open."
            }
            return "Subscribed. Keep Openlist open."
        }
        if pickup.phase == .connected { return "Waiting for your dot to subscribe." }
        if service.subscriptionEnd != nil { return "Subscription ended. Reconnect to wake your dot." }
        if pickup.configured { return "Finish setup in ChatGPT to wake your dot." }
        return "For private testing. You’ll need a tunnel key and a dot subscription."
    }

    private var pickupAction: String {
        if service.pickup.phase == .failed { return "Reconnect…" }
        if env.chatGPT.dotSubscribed { return "Manage…" }
        if service.pickup.configured { return service.subscriptionEnd != nil ? "Renew…" : "Continue…" }
        return "Set up…"
    }

    private func copy(_ format: DotMCPService.Configuration) -> Bool {
        do {
            let config = try service.configuration(format: format)
            let board = NSPasteboard.general
            board.prepareForNewContents(with: .currentHostOnly)
            guard board.setString(config, forType: .string) else { throw ChatGPTError.unavailable }
            let change = board.changeCount
            if format == .json || format == .codex {
                env.workbench.showTray("Copied on this Mac for one minute", icon: "doc.on.clipboard")
            }
            Task {
                try? await Task.sleep(for: .seconds(60))
                if board.changeCount == change { board.clearContents() }
            }
            return true
        } catch {
            env.store.actionError = "Couldn’t copy the private connection. Check the queue and try again."
            return false
        }
    }
}
#endif
