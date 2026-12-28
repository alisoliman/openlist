//
//  NextSettingsHandoffs.swift
//  openlist
//
//  Settings › Agents, first: handing tasks to coding agents. It's in beta, so
//  one switch turns all of it on. Under it, each agent with how to connect
//  it, who suggests tasks, and the folders lists remember.
//

import SwiftUI

struct NXHandoffSettings: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    /// The agent whose steps are open under its row.
    @State private var connecting: HandoffAgent?
    @State private var problem: String?

    var body: some View {
        let settings = env.settings
        let handoffs = env.handoffs
        // The first group on its page, whose switch says what it is.
        NXSettingsGroup(title: "Coding agents", footer: settings.handsOffTasks && !handoffs.agents.isEmpty
                        ? "An agent gets the task’s title, note, subtasks, link and files, and the title of the task it’s part of. Nothing else from Openlist." : nil) {
            NXSettingRow(label: "Hand tasks to coding agents", hint: "Press H on a task, and Claude Code, Codex or T3 Code does it. You check the result.") {
                Text("Beta")
                    .font(.system(size: NXType.caption, weight: .semibold))
                    .foregroundStyle(NX.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(NX.ink(0.06), in: Capsule())
                Toggle("Hand tasks to coding agents", isOn: Binding(get: { settings.handsOffTasks }, set: { turn($0) }))
                    .toggleStyle(NXSwitchStyle())
                    .labelsHidden()
                    .accessibilityHint("In beta")
            }
            if settings.handsOffTasks {
                if handoffs.agents.isEmpty {
                    NXSettingRow(label: "No agents on this Mac", hint: "Install Claude Code, Codex or T3 Code, then come back here.") {
                        Button("Look Again") { handoffs.lookForAgents() }
                    }
                }
                ForEach(HandoffAgent.allCases.filter(isHere)) { agent in
                    row(agent)
                    if connecting == agent { steps(agent).transition(.opacity) }
                }
                suggestions
                NXProjectAlerts()
                folders
            }
        }
        .animation(NXMotion.state(style), value: settings.handsOffTasks)
        .animation(NXMotion.state(style), value: connecting)
        .onAppear { if settings.handsOffTasks { handoffs.lookForAgents() } }
    }

    private func turn(_ on: Bool) {
        env.settings.handsOffTasks = on
        if on { env.handoffs.activate() } else { env.handoffs.deactivate() }
    }

    private func isHere(_ agent: HandoffAgent) -> Bool { HandoffLink.targets(for: agent).contains(where: env.handoffs.installed.contains) }

    // MARK: Agents

    @ViewBuilder
    private func row(_ agent: HandoffAgent) -> some View {
        let handoffs = env.handoffs
        let connected = handoffs.isConnected(agent)
        NXSettingRow(label: agent.name, hint: hint(agent, connected), hintColor: failure(agent) == nil ? NX.textSecondary : NX.redText, selectable: failure(agent) != nil) {
            if agent == .t3 {
                if handoffs.t3State == .connecting {
                    NXSettingStatus(text: "Waiting for T3 Code…")
                } else if connected {
                    NXSettingStatus(text: handoffs.t3.credential.map { "Connected until \($0.expiresAt.formatted(.dateTime.day().month(.wide)))" } ?? "Connected")
                    Button("Disconnect") { handoffs.disconnectT3() }
                } else {
                    Button("Connect…") { handoffs.connectT3() }
                }
            } else if connected {
                NXSettingStatus(text: agent == .codex && handoffs.hookHellos[.codex] == nil ? "Connected, no live updates" : "Connected")
                Button(connecting == agent ? "Done" : "Details") { open(agent) }
            } else {
                Button(connecting == agent ? "Done" : "Connect…") { open(agent) }
            }
        }
    }

    private func hint(_ agent: HandoffAgent, _ connected: Bool) -> String {
        if let failure = failure(agent) { return failure }
        switch agent {
        case .t3: return connected ? "Starts Claude Code and Codex in the background, each in a copy of your project."
            : "Connect it to start Claude Code and Codex in the background."
        case .codex where connected && env.handoffs.hookHellos[.codex] == nil: return "Choose Review hooks in Codex to see its steps here."
        default: return connected ? "You can follow its tasks from here." : "Opens with your task filled in. Connect it to follow it from here."
        }
    }

    private func failure(_ agent: HandoffAgent) -> String? {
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
            agents.isEmpty ? "An agent checks titles, notes and subtasks in lists with a folder. Connect T3 Code first."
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
