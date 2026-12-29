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

#if canImport(OpenlistMCP)
struct NXDotSettings: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @State private var stopping = false
    @State private var showingSetup = false
    @State private var showingLocal = false
    private var service: DotMCPService { env.dotHandoffs }

    var body: some View {
        NXSettingsGroup(title: "OpenAI Dots") {
            NXSettingToggle(label: "My dot",
                            hint: "A private queue on this Mac for tasks you send to your dot.",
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
                    NXSettingRow(label: "On this Mac", hint: localHint) {
                        Button(showingLocal ? "Hide setup" : "Set up…") { showingLocal.toggle() }
                            .accessibilityIdentifier("settings.dotLocalSetup")
                        Menu("Copy configuration", systemImage: "ellipsis") {
                            Button("ChatGPT Desktop / Codex · TOML") { _ = copy(.codex) }
                                .accessibilityIdentifier("settings.dotCodex")
                            Button("Dot Setup / Other clients · JSON") { _ = copy(.json) }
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
                    if env.chatGPT.dotSubscribed {
                        NXSettingRow(label: "Automatic pickup", hint: "Your dot gets a request ID when you send a handoff. Keep Openlist running on this Mac.") {
                            HStack(spacing: 8) {
                                NXSettingStatus(text: "Subscribed")
                                Button("Disconnect") { service.forgetSubscription() }
                                    .help("Stop waking the dot. Local pickup stays available.")
                            }
                        }
                    } else {
                        NXSettingRow(label: "On demand", hint: "Paste the task’s pickup request into your dot’s chat.") {
                            Button("Automatic pickup…") { showingSetup = true }
                                .accessibilityIdentifier("settings.dotGuide")
                                .popover(isPresented: $showingSetup, arrowEdge: .trailing) { setupGuide }
                        }
                    }
                }
            }
        }
        .animation(NXMotion.state(style), value: showingLocal)
        .onChange(of: service.enabled) { _, enabled in
            if !enabled { showingLocal = false; showingSetup = false }
        }
        .sheet(isPresented: $stopping) {
            NXConfirmationSheet(title: "Disconnect your dot?",
                                message: "Your dot won’t be able to pick up requests or return work. You can still review drafts already here.",
                                confirm: "Disconnect") { setEnabled(false) }
        }
    }

    private var localHint: String {
        guard let date = service.lastCatalogRead else { return "Connect ChatGPT Desktop or Codex without a tunnel." }
        return "A client requested the handoff tools on \(date.formatted(date: .abbreviated, time: .shortened))."
    }

    private func setEnabled(_ value: Bool) {
        service.setEnabled(value)
        if !value, !service.enabled { env.settings.clearDraftDefault(for: .dot) }
    }

    private var setupGuide: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Wake my dot automatically").font(.headline)
            Text("Use a personal tunnel. Everyone with access can read and answer your handoffs.")
            Link("Create an OpenAI tunnel ↗", destination: URL(string: "https://platform.openai.com/settings/organization/tunnels")!)
            Text("Connect with Openlist Dot Setup on this Mac.")
            Button("Copy private configuration") { _ = copy(.json) }
            Text("In ChatGPT, add a custom MCP server via Tunnel. Review the four tools.")
            Link("Open ChatGPT plugins ↗", destination: URL(string: "https://chatgpt.com/plugins")!)
            Text("Ask your dot to subscribe to handoff.requested. Look for Subscribed here.")
                .foregroundStyle(NX.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 350)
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
