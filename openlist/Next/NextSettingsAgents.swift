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
    @State private var format = MCPIntegration.ClientFormat.stdio
    @State private var port = ""
    /// A port typed outside the range, said on its row until it's changed.
    @State private var portError: String?
    @State private var confirmsTokenReset = false

    var body: some View {
        ChatGPTSettings(connection: env.chatGPT)
            .help("Hand off tasks with your ChatGPT plan. The MCP server can stay off.")
        localServer
    }

    @ViewBuilder private var localServer: some View {
        let settings = env.settings
        let mcp = env.mcp
        NXSettingsGroup(title: "AI Agents",
                        footer: settings.mcpEnabled
                            ? "Update client configurations after changing the port or token. HTTP clients need custom Authorization headers. Turning MCP off disconnects every agent."
                            : nil) {
            NXSettingToggle(label: "Enable MCP server", hint: "Agents on this Mac can read your lists and connected calendars",
                            isOn: Binding(get: { settings.mcpEnabled }, set: { mcp.setEnabled($0) }))
            NXSettingToggle(label: "Allow changes", hint: "Lets agents edit without asking",
                            isOn: Binding(get: { settings.mcpAllowsWrites }, set: { mcp.setAllowsWrites($0) }))
                .disabled(!settings.mcpEnabled)
            if case .failed(let error) = mcp.status {
                NXSettingRow(label: "Status", hint: error, hintColor: NX.redText, selectable: true) {
                    HStack(spacing: 10) {
                        NXSettingStatus(text: mcp.statusText)
                        Button("Retry") { mcp.restart() }
                    }
                }
            } else {
                NXSettingRow(label: "Status",
                             hint: settings.mcpEnabled
                                 ? "Keep Openlist open. Connections stay on this Mac and require a private token."
                                 : "Agents can connect while the server is on") {
                    NXSettingStatus(text: mcp.statusText)
                }
            }

            if settings.mcpEnabled {
                NXSettingRow(label: "Endpoint", hint: "Where clients reach Openlist on this Mac") {
                    Text(mcp.url)
                        .font(NX.mono(NXType.caption, weight: .regular))
                        .foregroundStyle(NX.textSecondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 9)
                        .background(NX.ink(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                NXSettingMenu(label: "Client configuration", hint: "Merge it into your client’s MCP settings and reconnect",
                              value: format.title,
                              entries: nxChoices(MCPIntegration.ClientFormat.allCases, selection: $format, title: \.title))
                NXSettingRow(label: "Connection details", hint: "This includes a private token: never share or commit it.") {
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
                NXSettingRow(label: "Port", hint: portError ?? "From 1024 to 65535", hintColor: portError == nil ? NX.textTertiary : NX.redText) {
                    HStack(spacing: 6) {
                        NXSettingField(placeholder: "Port", text: $port, width: 72, monospaced: true, onSubmit: applyPort)
                        Button("Apply", action: applyPort)
                            .disabled(Int(port) == settings.mcpPort)
                    }
                }
                NXSettingRow(label: "Access token", hint: "Resetting stops every existing client configuration") {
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
                                message: "Existing client configurations will stop working. Copy a new configuration for every client you still want to allow.",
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
