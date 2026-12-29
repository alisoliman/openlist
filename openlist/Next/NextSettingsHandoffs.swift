//
//  NextSettingsHandoffs.swift
//  openlist
//
//  Each project harness owns its account. The optional Openlist plugin
//  reports progress independently of the provider's sign-in.
//

import SwiftUI

struct NXHandoffSettings: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    /// The agent whose steps are open under its row.
    @State private var connecting: HandoffAgent?
    @State private var problem: String?
    @State private var showLogin = false

    var body: some View {
        let handoffs = env.handoffs
        NXSettingsGroup(title: "Projects", footer: handoffs.agents.isEmpty ? nil :
                            "Shares the task, its note, subtasks, links, files and parent title.") {
            ForEach(HandoffAgent.allCases) { agent in
                row(agent)
                if connecting == agent { steps(agent).transition(.opacity) }
            }
            if handoffs.isOn {
                suggestions
                NXProjectAlerts()
                folders
            }
        }
        .animation(NXMotion.state(style), value: handoffs.isOn)
        .animation(NXMotion.state(style), value: connecting)
        .onAppear { handoffs.findInstalledApps() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !handoffs.isOn { handoffs.findInstalledApps() }
        }
    }

    private func row(_ agent: HandoffAgent) -> some View {
        let handoffs = env.handoffs
        let enabled = handoffs.isEnabled(agent)
        let available = handoffs.isAvailable(agent)
        let local = handoffs.installedLocally(agent)
        let connected = enabled && handoffs.isConnected(agent)
        let title = HandoffHarness.project(agent).title
        return NXSettingRow(label: title, hint: hint(agent, available, connected),
                            hintColor: failure(agent) == nil ? NX.textSecondary : NX.redText,
                            selectable: failure(agent) != nil) {
            if enabled && agent == .t3 {
                if handoffs.t3State == .connecting {
                    NXSettingStatus(text: "Waiting for approval…")
                } else if connected {
                    Button("Disconnect") { handoffs.disconnectT3() }
                } else if available {
                    Button("Connect…") { handoffs.connectT3() }
                        .accessibilityIdentifier("settings.connect.t3")
                }
            } else if enabled && local {
                if agent == .claude && !handoffs.installed.contains(.claudeDesktop) {
                    Button("Sign in…") { showLogin.toggle() }
                        .popover(isPresented: $showLogin) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Run in Terminal to sign in to Claude Code.").font(HandoffStyle.body)
                                command("claude auth login")
                            }.padding(18).frame(width: 340)
                        }
                } else {
                    Button(connected ? "Account…" : "Sign in…") {
                        if !handoffs.openAccountApp(agent) {
                            handoffs.findInstalledApps()
                            env.workbench.showTray("Couldn’t open \(agent.name)", icon: "exclamationmark.circle")
                        }
                    }
                    .help("Opens \(agent.name) to manage your account. No task is shared.")
                    .accessibilityLabel("Open \(agent.name) to sign in or manage your account")
                    .accessibilityIdentifier("settings.account.\(agent.rawValue)")
                }
                Button(connecting == agent ? "Done" : "Updates…") { open(agent) }
                    .help("Connect the Openlist plugin to follow progress")
                    .accessibilityIdentifier("settings.updates.\(agent.rawValue)")
            }
            if available {
                Toggle(title, isOn: Binding(get: { enabled }, set: { on in
                    if connecting == agent { connecting = nil }
                    handoffs.setEnabled(on, for: agent)
                }))
                .toggleStyle(NXSwitchStyle())
                .labelsHidden()
                .disabled(agent == .t3 && handoffs.t3State == .connecting)
                .accessibilityLabel(title)
                .accessibilityIdentifier("settings.harness.\(agent.rawValue)")
            } else if enabled {
                Button("Turn off") { handoffs.setEnabled(false, for: agent) }
                    .accessibilityLabel("Turn off \(title)")
                    .accessibilityIdentifier("settings.harness.\(agent.rawValue)")
            } else {
                NXSettingStatus(text: "Not installed")
            }
        }
    }

    private func hint(_ agent: HandoffAgent, _ available: Bool, _ connected: Bool) -> String {
        let handoffs = env.handoffs
        if let failure = failure(agent) { return failure }
        guard available else { return handoffs.isEnabled(agent) ? "Unavailable on this Mac" : "" }
        if agent == .t3 {
            if connected, let credential = handoffs.t3.credential {
                return "Connected until \(credential.expiresAt.formatted(.dateTime.day().month(.wide)))"
            }
            return "Run enabled agents in the background."
        }
        guard handoffs.isEnabled(agent) else { return "" }
        if !handoffs.installedLocally(agent) { return "Connected through T3 Code" }
        if connected {
            return agent == .codex && handoffs.hookHellos[.codex] == nil ? "Review hooks in Codex for live updates." : "Live updates connected"
        }
        return handoffs.canStart(agent) ? "Background work via T3 Code" : ""
    }

    private func failure(_ agent: HandoffAgent) -> String? {
        guard env.handoffs.isEnabled(agent) else { return nil }
        if agent == .t3, case .failed(let message) = env.handoffs.t3State { return message }
        return problem.flatMap { connecting == agent ? $0 : nil }
    }

    private func open(_ agent: HandoffAgent) {
        problem = nil
        guard connecting != agent else { return connecting = nil }
        connecting = agent
        do { try env.handoffs.plugins.write() } catch { problem = "Openlist couldn’t write its plugin. \(error.localizedDescription)" }
    }

    /// What to do once, in the order to do it.
    @ViewBuilder
    private func steps(_ agent: HandoffAgent) -> some View {
        let plugins = env.handoffs.plugins
        let connected = env.handoffs.isConnected(agent)
        VStack(alignment: .leading, spacing: 12) {
            Text("Live updates").font(HandoffStyle.label).foregroundStyle(NX.textStrong)
            if plugins.isMovable {
                step(1, "Move Openlist to your Applications folder first, and open it from there.")
            } else if connected {
                Text(agent == .claude ? "To disconnect, run this in a terminal:" : "To disconnect, remove Openlist under Plugins in Codex, or run this:")
                    .font(.system(size: NXType.body)).foregroundStyle(NX.textStrong)
                command(agent == .claude ? "claude plugin uninstall \(plugins.name)@\(plugins.marketplace)" : "codex plugin remove \(plugins.name)@\(plugins.marketplace)")
                Button("Forget This Connection") { env.handoffs.forgetPlugin(agent); connecting = nil }
            } else if agent == .claude {
                step(1, "Run this in a terminal.")
                command(plugins.claudeCommand)
                step(2, "Start a new chat. This page then says Connected.")
            } else {
                step(1, "Open Openlist’s plugin in Codex and choose Install.")
                HStack(spacing: 8) {
                    Button("Open in Codex") { if let link = plugins.codexLink { _ = env.handoffs.system.open(link) } }
                    Button("Copy Command Instead") { copy(plugins.codexCommand) }
                }
                step(2, "Start a new chat, and trust Openlist’s hooks when Codex asks about them.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 4, leading: 14, bottom: 14, trailing: 14))
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number)").font(.system(size: NXType.callout, weight: .semibold)).foregroundStyle(NX.textSecondary).monospacedDigit()
            Text(text).font(.system(size: NXType.body)).foregroundStyle(NX.textStrong).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func command(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(verbatim: text)
                .font(NX.mono(NXType.caption, weight: .regular))
                .foregroundStyle(NX.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Copy") { copy(text) }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(NX.ink(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func copy(_ text: String) {
        env.handoffs.system.copy(text)
        env.workbench.showTray("Copied the command", icon: "doc.on.clipboard")
    }

    // MARK: Suggestions and folders

    private var suggestions: some View {
        let settings = env.settings
        let handoffs = env.handoffs
        let agents = handoffs.suggestingAgents
        let current = settings.suggestsHandoffs ? settings.suggestingAgent : nil
        let limit = "for up to \(HandoffCenter.looksADay) tasks a day."
        let hint = if let current {
            agents.contains(current)
                ? "\(current.name) reads titles, notes and subtasks in lists with a folder. Only you can start the work. Uses your \(current.name) plan, \(limit)"
                : "T3 Code can’t start \(current.name) now, so it reads nothing."
        } else {
            agents.isEmpty ? "Requires T3 Code and an enabled project agent."
                : "An agent checks titles, notes and subtasks in lists with a folder. Uses its plan, \(limit)"
        }
        let choices = [nil] + HandoffAgent.allCases.filter { agents.contains($0) || $0 == current }.map(Optional.some)
        return NXSettingMenu(label: "Suggest project work", hint: hint, value: current?.name ?? "Off",
                             entries: nxChoices(choices, selection: Binding(get: { current }, set: { agent in
                                 settings.suggestsHandoffs = agent != nil
                                 if let agent { settings.suggestingAgent = agent }
                                 if agent == nil { handoffs.stopLooking() } else { handoffs.lookSoon() }
                             }), title: { $0?.name ?? "Off" }))
            .disabled(agents.isEmpty && current == nil)
    }

    /// The folder each list's tasks go to. Forgetting one asks again next time.
    @ViewBuilder
    private var folders: some View {
        let known = env.handoffs.choices.compactMap { id, choices -> (list: TaskList, choices: HandoffChoices)? in
            env.store.list(id: id).map { ($0, choices) }
        }.sorted { $0.list.displayTitle.localizedStandardCompare($1.list.displayTitle) == .orderedAscending }
        ForEach(known, id: \.list.id) { item in
            NXSettingRow(label: item.list.displayTitle, hint: item.choices.place.map { "\(item.choices.agent.name) works in \($0.shortPath)" } ?? "\(item.choices.agent.name), with no folder") {
                Button("Forget") { env.handoffs.forgetFolder(of: item.list.id) }
                    .help("The next handoff from this list asks where to work")
                    .accessibilityLabel("Forget how \(item.list.displayTitle) hands off")
            }
        }
    }
}
