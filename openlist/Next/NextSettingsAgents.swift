//
//  NextSettingsAgents.swift
//  openlist
//
//  Settings for task handoff and connections from local MCP clients.
//

import AppKit
import SwiftUI

struct NXAgentSettings: View {
    @Environment(AppEnvironment.self) private var env
    let title: String
    @State private var format = MCPIntegration.ClientFormat.stdio
    @State private var port = ""
    /// A port typed outside the range, said on its row until it's changed.
    @State private var portError: String?
    @State private var confirmsTokenReset = false

    var body: some View {
        routing
        ChatGPTSettings(connection: env.chatGPT)
            .onChange(of: env.chatGPT.enabled) { _, enabled in
                if !enabled { env.settings.clearDraftDefault() }
            }
        #if canImport(OpenlistMCP)
        if env.chatGPT.connected {
            NXDotSettings()
        } else {
            NXSettingsGroup(title: "OpenAI Dots") {
                NXSettingRow(label: "My dot", hint: "Sign in with ChatGPT above to enable private handoffs.") {
                    NXSettingStatus(text: "Off")
                }
            }
        }
        #elseif DEBUG
        if HandoffSample.current != nil, env.chatGPT.connected {
            NXSettingsGroup(title: "OpenAI Dots") {
                NXSettingToggle(label: "My dot", hint: "Sample queue on this Mac.",
                                isOn: Binding(get: { env.chatGPT.dotAvailable }, set: { active in
                                    env.chatGPT.dotAvailable = active
                                    if !active { env.settings.clearDraftDefault(for: .dot) }
                                }))
                    .accessibilityIdentifier("settings.harness.dot")
            }
        }
        #endif
        NXHandoffSettings()
        localServer
    }

    private var routing: some View {
        let choices = env.harnesses
        let saved = env.settings.defaultHarness
        let available = choices.contains(saved)
        let hint = if !available {
            "\(saved.title) is unavailable. Reconnect it or choose another harness."
        } else if choices.count == 1 {
            "Enable a harness below to get started."
        } else if saved == .automatic {
            env.handoffs.agents.isEmpty ? "Press H to use ChatGPT." : "H starts with \(env.handoffs.agent(for: nil).name)."
        } else {
            "Press H to use \(saved.title). Saved list settings take priority."
        }
        return NXSettingsGroup(title: "Handoffs · Beta") {
            NXSettingMenu(label: "Default harness", hint: hint, value: saved.title,
                          entries: nxChoices(choices, selection: Binding(get: { saved }, set: { new in
                              if env.harnesses.contains(new) { env.settings.defaultHarness = new }
                          }), title: \.title))
                .disabled(available && choices.count == 1)
                .accessibilityIdentifier("settings.defaultHarness")
        }
    }

    @ViewBuilder private var localServer: some View {
        let settings = env.settings
        let mcp = env.mcp
        NXSettingsGroup(title: title, footer: settings.mcpEnabled ? "Update each client if you change the port or token." : nil) {
            NXSettingToggle(label: "Enable MCP server", hint: "Agents on this Mac can read your tasks, lists and connected calendars.",
                            isOn: Binding(get: { settings.mcpEnabled }, set: { mcp.setEnabled($0) }))
                .help("Turning off this server disconnects library clients. Your private handoffs keep working.")
            NXSettingToggle(label: "Allow changes without asking",
                            isOn: Binding(get: { settings.mcpAllowsWrites }, set: { mcp.setAllowsWrites($0) }))
                .disabled(!settings.mcpEnabled)
            #if canImport(OpenlistMCP)
            if settings.mcpEnabled {
                NXSettingToggle(label: "Share task events",
                                hint: mcp.subscriptionCount == 0 ? "Task IDs only, with local clients or verified OpenAI subscribers."
                                : (mcp.subscriptionCount == 1 ? "1 subscription · Task IDs only" : "\(mcp.subscriptionCount) subscriptions · Task IDs only"),
                                isOn: Binding(get: { mcp.taskEventsEnabled }, set: { mcp.setTaskEventsEnabled($0) }))
                    .help("Notify subscribers when tasks are created, completed or overdue. Turning this off removes all subscriptions. Private handoffs keep working.")
            }
            #endif
            if case .failed(let error) = mcp.status {
                NXSettingRow(label: "Status", hint: error, hintColor: NX.redText, selectable: true) {
                    HStack(spacing: 10) {
                        NXSettingStatus(text: mcp.statusText)
                        Button("Retry") { mcp.restart() }
                    }
                }
            } else if settings.mcpEnabled {
                NXSettingRow(label: "Status", hint: "Keep Openlist open on this Mac.") {
                    NXSettingStatus(text: mcp.statusText)
                }
            }

            if settings.mcpEnabled {
                NXSettingRow(label: "Endpoint") {
                    Text(mcp.url)
                        .font(NX.mono(NXType.caption, weight: .regular))
                        .foregroundStyle(NX.textSecondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 9)
                        .background(NX.ink(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                NXSettingMenu(label: "Client", hint: format == .vscode ? "HTTP requires a custom Authorization header." : "",
                              value: format.title,
                              entries: nxChoices(MCPIntegration.ClientFormat.allCases, selection: $format, title: \.title))
                    .help("Add the configuration to your client’s MCP settings and reconnect.")
                NXSettingRow(label: "Connection details", hint: "Never share or commit the configuration or token.") {
                    HStack(spacing: 6) {
                        Button("Copy Configuration") {
                            copy("Copied the client configuration") { try mcp.configuration(for: format) }
                        }
                        Button("Copy Token") {
                            copy("Copied the access token") { try mcp.accessToken() }
                        }
                    }
                    .disabled(!mcp.isRunning)
                }
                NXSettingRow(label: "Port", hint: portError ?? "", hintColor: NX.redText) {
                    HStack(spacing: 6) {
                        NXSettingField(placeholder: "Port", text: $port, width: 72, monospaced: true, onSubmit: applyPort)
                        Button("Apply", action: applyPort)
                            .disabled(Int(port) == settings.mcpPort)
                    }
                }
                .help("Choose a port from 1024 to 65535.")
                NXSettingRow(label: "Access token") {
                    Button("Reset Access Token…", role: .destructive) {
                        confirmsTokenReset = true
                    }
                    .disabled(!settings.mcpEnabled || mcp.status == .starting)
                }
            }
        }
        .onAppear { port = String(settings.mcpPort) }
        .onChange(of: settings.mcpPort) { _, value in port = String(value) }
        .onChange(of: port) { portError = nil }
        .sheet(isPresented: $confirmsTokenReset) {
            NXConfirmationSheet(title: "Reset the MCP access token?",
                                message: "All clients will lose access. Copy a new configuration for each client you want to reconnect.",
                                confirm: "Reset Access Token") { mcp.restart(rotatingToken: true) }
        }
    }

    private func applyPort() {
        guard !env.mcp.setPort(port) else { return }
        let error = "Choose a port from 1024 to 65535."
        portError = error
        AccessibilityNotification.Announcement(error).post()
    }

    /// Said in the tray, as every other copy is; one that fails is the red card.
    private func copy(_ feedback: String, _ value: () throws -> String) {
        do {
            let text = try value()
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(text, forType: .string) else {
                env.store.actionError = "The connection details could not be copied. Try again."
                return
            }
            env.workbench.showTray(feedback, icon: "doc.on.clipboard")
        } catch {
            env.store.actionError = error.localizedDescription
        }
    }
}
