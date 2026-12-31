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

    private enum Details: String { case dot, projects, library }
    @State private var expanded: Details?

    var body: some View {
        ChatGPTSettings(connection: env.chatGPT)
            .onChange(of: env.chatGPT.enabled) { _, enabled in
                if !enabled { env.settings.clearDraftDefault() }
            }
        if env.harnesses.count > 2 || env.settings.defaultHarness != .automatic {
            routing
        }
        NXSettingsGroup(title: "Other connections") {
            if env.chatGPT.connected {
                dot
                if CodexTaskAgent.installed || env.chatGPT.codexDraftsEnabled {
                    codex
                }
            }
            let projects = env.handoffs.agents.map { HandoffHarness.project($0).title }
            disclosure(.projects, "Coding agents", status: projects.isEmpty ? "Off" : projects.joined(separator: " · "))
            if expanded == .projects { NXHandoffSettings() }
            disclosure(.library, title, status: env.settings.mcpEnabled ? env.mcp.statusText : "Off")
            if expanded == .library { localServer }
        }
    }

    private var routing: some View {
        let choices = env.harnesses
        let saved = env.settings.defaultHarness
        let available = choices.contains(saved)
        let hint = if !available {
            "\(saved.title) is unavailable. Reconnect or choose another agent."
        } else if saved == .automatic {
            env.chatGPT.connected ? "H starts with ChatGPT outside saved projects." : "H starts with \(env.handoffs.agent(for: nil).name)."
        } else {
            "Press H on a task. Saved project settings take priority."
        }
        return NXSettingsGroup(title: "") {
            NXSettingMenu(label: "Default agent", hint: hint, isError: !available, value: saved.title,
                          entries: nxChoices(choices, selection: Binding(get: { saved }, set: { new in
                              if env.harnesses.contains(new) { env.settings.defaultHarness = new }
                          }), title: \.title))
                .accessibilityIdentifier("settings.defaultHarness")
        }
    }

    private func disclosure(_ section: Details, _ label: String, status: String) -> some View {
        let open = expanded == section
        return Button { expanded = open ? nil : section } label: {
            NXSettingRow(label: label) {
                Text(verbatim: status)
                    .font(HandoffStyle.meta).foregroundStyle(NX.textSecondary)
                    .multilineTextAlignment(.trailing)
                DisclosureChevron(expanded: open)
                    .font(HandoffStyle.meta.weight(.semibold)).foregroundStyle(NX.textSecondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(NXPressable(.dim))
        .accessibilityLabel(label)
        .accessibilityValue("\(status), \(open ? "Expanded" : "Collapsed")")
        .accessibilityIdentifier("settings.connection.\(section.rawValue)")
    }

    @ViewBuilder private var dot: some View {
        #if canImport(OpenlistMCP)
        let service = env.dotHandoffs
        let status = if !service.enabled { "Off" }
        else if service.status == .unavailable || service.pickup.phase == .failed { "Reconnect" }
        else if env.dotPickupMode == .automatic { "Automatic pickup" }
        else if env.dotPickupMode == .reconnect { service.subscriptionEnd == nil ? "Finish setup" : "Renew pickup" }
        else if env.dotPickupMode == .manual { "Manual pickup" }
        else { "Starting…" }
        disclosure(.dot, "My dot · Private beta", status: status)
            .onAppear {
                if expanded == nil, env.dotPickupMode == .reconnect || service.status == .unavailable {
                    expanded = .dot
                }
            }
        if expanded == .dot { NXDotSettings() }
        #elseif DEBUG
        if HandoffSample.current != nil {
            let status = !env.chatGPT.dotAvailable ? "Off" : env.chatGPT.dotSubscribed ? "Automatic pickup" : "Manual pickup"
            disclosure(.dot, "My dot · Private beta", status: status)
            if expanded == .dot {
                NXSettingToggle(label: "My dot", hint: "Sample queue on this Mac.",
                                isOn: Binding(get: { env.chatGPT.dotAvailable }, set: { active in
                                    env.chatGPT.dotAvailable = active
                                    if !active { env.settings.clearDraftDefault(for: .dot) }
                                }))
                    .accessibilityIdentifier("settings.harness.dot")
            }
        }
        #endif
    }

    private var codex: some View {
        NXSettingToggle(label: "Codex draft",
                        hint: CodexTaskAgent.installed ? "Uses your ChatGPT account without project access." : "Install Codex or ChatGPT on this Mac.",
                        isOn: Binding(get: { env.chatGPT.codexDraftsEnabled }, set: { on in
                            env.chatGPT.codexDraftsEnabled = on
                            if !on { env.settings.clearDraftDefault(for: .codex) }
                        }))
            .disabled(!CodexTaskAgent.installed && !env.chatGPT.codexDraftsEnabled)
            .accessibilityIdentifier("settings.codexDrafts")
    }

    @ViewBuilder private var localServer: some View {
        let settings = env.settings
        let mcp = env.mcp
        NXSettingsGroup(title: "", footer: settings.mcpEnabled ? "Update each client if you change the port or token." : nil) {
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
                    .help("Notify subscribers when tasks change or become overdue. Turning this off removes all subscriptions. Private handoffs keep working.")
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
