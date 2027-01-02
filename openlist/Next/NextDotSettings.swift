//
//  NextDotSettings.swift
//  openlist
//

import AppKit
import SwiftUI

/// Keep retry next to the failed assignment. A different Site or a late
/// claim invalidates the button even if this view is a frame behind.
struct NXDotRetry: View {
    @Environment(AppEnvironment.self) private var env
    let job: ChatGPTConnection.Handoff

    var body: some View {
        Button("Try again", systemImage: "arrow.clockwise") { env.chatGPT.notifyAgain(job) }
            .font(HandoffStyle.label)
            .fixedSize()
            .handoffPress()
            .accessibilityLabel("Notify my dot again")
            .accessibilityIdentifier("handoff.retryDot")
    }
}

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

/// Keep the connection sheet on the task that needs it. Use a stable
/// parent so the work stays put through a change of status.
/// Opening the guide never initiates delivery.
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
    @State private var stopping = false
    @State private var showingSetup = false
    @State private var showingLocal = false
    private var service: DotMCPService { env.dotHandoffs }

    var body: some View {
        NXSettingsGroup(title: "") {
            switch service.status {
            case .starting:
                NXSettingRow(label: "My dot") { NXSettingStatus(text: "Starting…") }
            case .unavailable:
                NXSettingRow(label: "My dot · Beta", hint: "Close other copies of Openlist on this Mac.",
                             hintColor: NX.redText) {
                    Button("Try again") { service.retry() }
                    Button("Disconnect…") { stopping = true }
                }
            case .off, .running:
                NXSettingRow(label: "My dot · Beta", hint: hint) {
                    Button(actionTitle) { showingSetup = true }
                        .accessibilityIdentifier("settings.dotGuide")
                    Menu("More options", systemImage: "ellipsis") {
                        if service.enabled {
                            if service.site != nil {
                                Button("Switch to manual pickup") { _ = service.useLocalOnly() }
                            } else {
                                Button(showingLocal ? "Hide local setup" : "Show local setup") { showingLocal.toggle() }
                            }
                            Menu("Copy local configuration") {
                                Button("ChatGPT Desktop / Codex · TOML") { _ = copy(.codex) }
                                Button("Other clients · JSON") { _ = copy(.json) }
                                Text("Private key included. Keep out of chat.")
                            }
                            Divider()
                            Button("Disconnect…", role: .destructive) { stopping = true }
                        } else {
                            Button("Set up manual pickup") {
                                Task {
                                    await service.enableManualPickup()
                                    showingLocal = service.enabled
                                }
                            }
                            .accessibilityIdentifier("settings.dotLocalSetup")
                        }
                    }
                    .labelStyle(.iconOnly)
                    .help("More options for My dot")
                    .fixedSize()
                }
                if showingLocal && service.status == .running && service.site == nil {
                    NXDotLocalSetup(copy: copy)
                }
            }
        }
        .disabled(ReviewSession.identifier != nil || env.chatGPT.busy)
        .onChange(of: env.chatGPT.active?.id) { _, _ in showingLocal = false }
        .modifier(NXDotPickupGuide(showing: $showingSetup))
        .sheet(isPresented: $stopping) {
            NXConfirmationSheet(title: "Disconnect your dot?",
                                message: "Pending requests will stop. Drafts already here stay available.",
                                confirm: "Disconnect") {
                service.setEnabled(false)
                if !service.enabled {
                    showingLocal = false
                    env.settings.clearDraftDefault(for: .dot)
                }
            }
        }
    }

    private var actionTitle: String {
        if !service.enabled { return "Connect…" }
        if service.site == nil { return "Automate pickup…" }
        return env.chatGPT.dotSubscribed ? "Details…" : "Continue…"
    }

    private var hint: String {
        if !service.enabled { return "Ask your dot for a draft right in a task." }
        if service.site == nil { return "Manual pickup in your dot’s chat." }
        if env.chatGPT.dotSubscribed { return "Automatic pickup on this Mac." }
        return "Finish connecting to get drafts here."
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
