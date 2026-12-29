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
                Label(copied ? "Request copied" : "Copy pickup request", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(HandoffStyle.label)
            }
        }
        .handoffPress()
        .accessibilityLabel(copied ? "Request copied" : "Copy pickup request")
        .help(copied ? "Paste in your dot’s chat." : "Copy the handoff ID and pickup instructions for your dot’s chat.")
        .accessibilityIdentifier("handoff.copyPickup")
    }
}

#if canImport(OpenlistMCP)
struct NXDotSettings: View {
    @Environment(AppEnvironment.self) private var env
    @State private var stopping = false
    @State private var showingSetup = false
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
                    NXSettingRow(label: "Local connection", hint: "Add this to your MCP client. It contains a private key. Never paste it into chat.") {
                        Menu("Copy configuration") {
                            Button("ChatGPT Desktop / Codex · TOML") { copy(.codex) }
                                .accessibilityIdentifier("settings.dotCodex")
                            Button("Dot Setup / Other clients · JSON") { copy(.json) }
                                .accessibilityIdentifier("settings.dotJSON")
                        }
                        .fixedSize()
                        .accessibilityIdentifier("settings.dotConfig")
                    }
                    if env.chatGPT.dotSubscribed {
                        NXSettingRow(label: "Automatic pickup", hint: "Your dot gets a request ID when you send a handoff. Keep Openlist running on this Mac.") {
                            HStack(spacing: 8) {
                                NXSettingStatus(text: "Subscribed")
                                Button("Disconnect") { service.forgetSubscription() }
                                    .help("Stop waking the dot. Local pickup stays available.")
                            }
                        }
                    } else {
                        NXSettingRow(label: "On demand", hint: "Copy a pickup request from a waiting task and send it to your dot.") {
                            Button("Automatic pickup…") { showingSetup = true }
                                .accessibilityIdentifier("settings.dotGuide")
                                .popover(isPresented: $showingSetup, arrowEdge: .trailing) { setupGuide }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $stopping) {
            NXConfirmationSheet(title: "Disconnect your dot?",
                                message: "Your dot won’t be able to pick up requests or return work. You can still review drafts already here.",
                                confirm: "Disconnect") { setEnabled(false) }
        }
    }

    private func setEnabled(_ value: Bool) {
        service.setEnabled(value)
        if !value, !service.enabled { env.settings.clearDraftDefault(for: .dot) }
    }

    private var setupGuide: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Wake my dot automatically").font(.headline)
            Text("Use a dedicated personal tunnel. Anyone who can use it can read and answer assignments you send to My dot.")
            Link("Create an OpenAI tunnel ↗", destination: URL(string: "https://platform.openai.com/settings/organization/tunnels")!)
            Text("Copy the JSON configuration. Use it in Openlist Dot Setup to connect to your tunnel.")
            Text("In ChatGPT, choose Add → Add custom MCP server. Select Tunnel and review the four handoff tools before approving.")
            Link("Open ChatGPT plugins ↗", destination: URL(string: "https://chatgpt.com/plugins")!)
            Text("Ask your dot to subscribe to handoff.requested. Keep both Mac apps open. Subscribed will appear here after verification.")
                .foregroundStyle(NX.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 350)
    }

    private func copy(_ format: DotMCPService.Configuration) {
        do {
            let config = try service.configuration(format: format)
            let board = NSPasteboard.general
            board.prepareForNewContents(with: .currentHostOnly)
            guard board.setString(config, forType: .string) else { throw ChatGPTError.unavailable }
            let change = board.changeCount
            env.workbench.showTray("Copied on this Mac for one minute", icon: "doc.on.clipboard")
            Task {
                try? await Task.sleep(for: .seconds(60))
                if board.changeCount == change { board.clearContents() }
            }
        } catch { env.store.actionError = "Couldn’t copy the private connection. Check the queue and try again." }
    }
}
#endif
