//
//  NextDotSettings.swift
//  openlist
//

#if canImport(OpenlistMCP)
import AppKit
import SwiftUI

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
                    NXSettingRow(label: "Local connection", hint: "Includes a private token for the MCP client on this Mac.") {
                        Button("Copy Configuration") { copy() }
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
                        NXSettingRow(label: "On demand", hint: "Ask your dot to check Openlist Handoffs, or set up automatic pickup.") {
                            Button("Setup guide") { showingSetup = true }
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
            Text("Copy the configuration here. In Openlist Dot Setup, use the copied configuration and connect to your private tunnel.")
            Text("In ChatGPT, choose Add → Add custom MCP server. Select Tunnel and review the four handoff tools before approving.")
            Link("Open ChatGPT plugins ↗", destination: URL(string: "https://chatgpt.com/plugins")!)
            Text("Ask your dot to subscribe to handoff.requested. Keep both Mac apps open. Subscribed will appear here after verification.")
                .foregroundStyle(NX.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(width: 350)
    }

    private func copy() {
        do {
            let config = try service.configuration()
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
