//
//  HandoffsScreen.swift
//  openlist
//

import SwiftData
import SwiftUI

/// A destination of its own. Today still answers "what do I need to do?".
/// This page separates decisions, work in flight, and things already saved.
struct HandoffsScreen: View {
    #if os(macOS)
    @Environment(AppEnvironment.self) private var env
    #else
    @Environment(PhoneEnvironment.self) private var env
    #endif
    @State private var selected: Target?
    @State private var historyExpanded = false
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Target: Identifiable {
        let id = UUID()
        var taskID: UUID?
    }

    private var connection: ChatGPTConnection { env.chatGPT }

    #if os(macOS)
    private var canChoose: Bool { connection.canDraft || env.handoffs.isOn && !env.handoffs.agents.isEmpty }
    private var hasPast: Bool { !connection.recent.isEmpty || !env.handoffs.recentProjects.isEmpty }

    private func summary(for tickets: [HandoffTicket]) -> String {
        guard !tickets.isEmpty else { return "" }
        return HandoffTicket.Group.allCases.compactMap { group -> String? in
            let count = tickets.count { $0.group == group }
            guard count > 0 else { return nil }
            switch group {
            case .needsYou: return count == 1 ? "1 needs you" : "\(count) need you"
            case .working: return "\(count) in progress"
            case .ready: return "\(count) ready to review"
            case .suggestions: return count == 1 ? "1 suggestion" : "\(count) suggestions"
            }
        }.joined(separator: " · ")
    }
    #else
    private var canChoose: Bool { connection.connected }
    private var hasPast: Bool { !connection.recent.isEmpty }
    #endif

    var body: some View {
        page
            .foregroundStyle(HandoffStyle.ink)
            .onAppear {
                connection.viewingHandoffs = true
                connection.banner = nil
            }
            .onDisappear { connection.viewingHandoffs = false }
            .onChange(of: connection.revealTaskID, initial: true) { _, task in
                guard let task else { return }
                connection.revealTaskID = nil
                if connection.handoffs[task] != nil || connection.planner.entries[task] != nil {
                    selected = Target(taskID: task)
                }
            }
            .sheet(item: $selected) { target in
                if let id = target.taskID {
                    TaskHandoffSheet(taskID: id).environment(env)
                } else {
                    HandoffTaskPicker(store: env.store).environment(env)
                }
            }
    }

    #if os(macOS)
    private var page: some View {
        let tickets = env.agentTickets
        return NXPageScroll(topMargin: NXShellMetrics.pageTop + NXShellMetrics.titleOffset) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Text("Agents")
                        .font(.system(size: NXType.pageTitle, weight: .bold))
                        .kerning(-NXType.pageTitle * 0.025)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityValue(Text(verbatim: summary(for: tickets)))
                    Spacer()
                    if canChoose, !tickets.isEmpty || hasPast { newHandoff }
                }
                contents(tickets).padding(.top, 28)
            }
            .nxTaskPageWidth()
            .padding(.horizontal, NXShellMetrics.pageSide)
        }
        .modifier(NXPageEntrance())
    }
    #else
    private var page: some View {
        OLScreen(identifier: PhoneRoute.handoffs.screenIdentifier) {
            VStack(alignment: .leading, spacing: 0) {
                OLPageBar {
                    OLRoundBackButton(env.backTitle(for: .handoffs)) { env.navigator.pop() }
                } trailing: {
                    if connection.draftAccount != nil, connection.hasWork || !connection.recent.isEmpty {
                        OLRoundButton("paperplane", label: "New handoff", identifier: "handoffs.new") { selected = Target() }
                    }
                }
                OLTitle("Handoffs").padding(.horizontal, OLMetrics.contentInset).padding(.top, 8)
                    .accessibilityValue(Text(verbatim: connection.hasWork ? connection.statusSummary : ""))
            }
        } content: {
            contents(HandoffTicket.all(connection)).padding(.horizontal, OLMetrics.contentInset).padding(.top, 24)
        }
        .onChange(of: connection.showsHandoffs, initial: true) { _, shown in
            if !shown, env.navigator.visibleRoute == .handoffs { env.navigator.pop() }
        }
    }
    #endif

    private var newHandoff: some View {
        Button { selected = Target() } label: { Label("Choose a task", systemImage: "paperplane") }
            .buttonStyle(HandoffPrimary())
            .accessibilityIdentifier("handoffs.new")
    }

    private func contents(_ tickets: [HandoffTicket]) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            if let message = connection.workspaceNotice {
                Label(message, systemImage: "exclamationmark.triangle").font(HandoffStyle.body)
            }
            if connection.enabled && connection.draftAccount == nil {
                Text("Sign in again in Settings to continue.").font(HandoffStyle.body)
            } else if let issue = connection.planner.automaticFailure {
                Label("Couldn’t suggest help. \(issue.localizedDescription)", systemImage: "info.circle")
                    .font(HandoffStyle.meta)
                    .foregroundStyle(HandoffStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if tickets.isEmpty, !hasPast {
                empty
            } else {
                if tickets.isEmpty { Text("You’re all caught up").font(HandoffStyle.body).foregroundStyle(HandoffStyle.muted) }
                ForEach(HandoffTicket.Group.allCases, id: \.self) { group in
                    let items = tickets.filter { $0.group == group }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            section(group.rawValue, count: items.count)
                            VStack(spacing: 0) {
                                ForEach(items) { ticket in
                                    if ticket.id != items.first?.id {
                                        Divider().padding(.leading, type.isAccessibilitySize ? 16 : 50)
                                    }
                                    HandoffTicketRow(ticket: ticket) { show(ticket) }
                                        .contextMenu { menu(ticket) }
                                }
                            }
                            .background(HandoffStyle.paper)
                            .clipShape(.rect(cornerRadius: 16))
                            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(HandoffStyle.edge).allowsHitTesting(false) }
                        }
                    }
                }
                if hasPast { activity }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 30)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: tickets.map(\.id))
    }

    private func section(_ title: String, count: Int) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.headline)
            Text(count, format: .number).font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func show(_ ticket: HandoffTicket) {
        #if os(macOS)
        if ticket.coding != nil || ticket.codingSuggestion {
            openTask(ticket.taskID)
            return
        }
        #endif
        selected = Target(taskID: ticket.taskID)
    }

    @ViewBuilder private func menu(_ ticket: HandoffTicket) -> some View {
        #if os(macOS)
        if let job = ticket.coding {
            if env.handoffs.canOpenChat(job) { Button("Open Chat") { env.handoffs.openChat(ticket.taskID) } }
            Button(job.background && !job.isYours ? "Stop \(job.agent.name)" : "Take Back") {
                env.handoffs.takeBack(ticket.taskID)
            }
        } else if ticket.codingSuggestion {
            Button("Choose how to hand off…") { env.handoffs.choose([ticket.taskID]) }
            Button("Dismiss suggestion") { env.handoffs.dismissSuggestion(ticket.taskID) }
        }
        #endif
        Button("Open task", systemImage: "arrow.up.forward.square") { openTask(ticket.taskID) }
        if let job = connection.handoffs[ticket.taskID], case .running = job.state {
            if job.canRestore {
                Button("Keep previous draft", systemImage: "arrow.uturn.backward") { connection.restoreDraft(job) }
            } else {
                Button("Stop handoff", systemImage: "stop.circle", role: .destructive) { connection.discard(job) }
            }
        } else if connection.planner.entries[ticket.taskID] != nil {
            Button("Dismiss suggestion", systemImage: "xmark") { connection.planner.dismiss(ticket.taskID) }
        }
    }

    private var introduction: String {
        #if os(macOS)
        if !connection.connected && connection.dotAvailable {
            return "Press H on a task to ask your dot. Questions and drafts will appear here."
        }
        if env.handoffs.isOn {
            if !canChoose { return "Connect a coding agent in Settings or sign in with ChatGPT to get started." }
            if !connection.connected { return "Press H on a task to hand it to a coding agent. Press ⇧H to choose the folder and how it works." }
            return "Ask for research, steps or a draft. For work in a project, press ⇧H on a task to choose a coding agent."
        }
        #endif
        return connection.planner.automatic
            ? "When ChatGPT spots a way to help with a new task, you’ll see it here. You choose what to send."
            : "Pick a task to research, plan or draft. Follow its progress here and decide what to keep."
    }

    private var empty: some View {
        VStack(spacing: 12) {
            HandoffFlight().frame(width: 180, height: 100).accessibilityHidden(true)
            Text("Start with one task").font(HandoffStyle.title)
            Text(introduction)
                .font(HandoffStyle.body)
                .foregroundStyle(HandoffStyle.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 340)
            if canChoose { newHandoff.padding(.top, 8) }
            #if os(macOS)
            if !canChoose { Button("Agent settings…") { env.handoffs.openSettings() }.buttonStyle(HandoffPrimary()) }
            #endif
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 30)
        .frame(maxWidth: .infinity)
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { historyExpanded.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "clock.arrow.circlepath")
                    Text("History")
                    Image(systemName: historyExpanded ? "chevron.down" : "chevron.forward")
                        .imageScale(.small)
                }
                .font(HandoffStyle.label)
                .foregroundStyle(HandoffStyle.muted)
                .frame(minHeight: HandoffStyle.hit)
                .contentShape(.rect)
            }
            .handoffPress()
            .accessibilityLabel("History")
            .accessibilityValue(historyExpanded ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("handoffs.history")
            if historyExpanded {
                if !connection.recent.isEmpty { history }
                #if os(macOS)
                let projects = env.handoffs.recentProjects
                if !projects.isEmpty { NXAgentHistory(history: projects) }
                #endif
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                section("Recently saved", count: connection.recent.count)
                Spacer()
                Button("Clear") { connection.clearRecent() }
                    .font(HandoffStyle.meta)
                    .handoffPress()
                    .frame(minHeight: HandoffStyle.hit)
                    .accessibilityLabel("Clear handoff history")
                    .accessibilityHint("Your tasks and saved changes stay in Openlist.")
            }
            ForEach(connection.recent) { receipt in
                Button { openTask(receipt.taskID) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle").foregroundStyle(HandoffStyle.muted)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: receipt.title).font(HandoffStyle.label).lineLimit(2)
                            Text(verbatim: "\(receipt.agent.rawValue) · \(receipt.outcome)")
                                .font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                        }
                        Spacer()
                        Text(receipt.date, style: .relative).font(HandoffStyle.meta)
                            .foregroundStyle(HandoffStyle.muted)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(.vertical, 6)
                    .frame(minHeight: HandoffStyle.hit)
                    .contentShape(.rect)
                }
                .handoffPress()
                .accessibilityIdentifier("handoffs.receipt")
            }
        }
    }

    private func openTask(_ id: UUID) {
        guard let task = env.store.block(id: id), !task.isTrashed else {
            env.store.actionError = "This task is no longer available."
            return
        }
        #if os(macOS)
        env.workbench.openHandoffTask(task)
        #else
        env.navigator.open(.taskDetail(id))
        #endif
    }
}

/// A folded paper plane and one dotted flight path, drawn in the host's inks.
private struct HandoffFlight: View {
    var body: some View {
        Canvas { context, _ in
            var trail = Path()
            trail.move(to: CGPoint(x: 8, y: 58))
            trail.addCurve(to: CGPoint(x: 79, y: 61), control1: CGPoint(x: 46, y: 110), control2: CGPoint(x: 96, y: 80))
            trail.addCurve(to: CGPoint(x: 110, y: 50), control1: CGPoint(x: 57, y: 35), control2: CGPoint(x: 39, y: 105))
            context.stroke(trail, with: .color(HandoffStyle.muted.opacity(0.7)),
                           style: .init(lineWidth: 1.7, lineCap: .round, dash: [2, 6]))
            let tip = CGPoint(x: 164, y: 9)
            func fold(_ a: CGPoint, _ b: CGPoint, color: Color) {
                var triangle = Path()
                triangle.move(to: tip)
                triangle.addLine(to: a)
                triangle.addLine(to: b)
                triangle.closeSubpath()
                context.fill(triangle, with: .color(color))
            }
            fold(CGPoint(x: 79, y: 32), CGPoint(x: 111, y: 45), color: HandoffStyle.ink.opacity(0.24))
            fold(CGPoint(x: 111, y: 45), CGPoint(x: 114, y: 70), color: HandoffStyle.ink.opacity(0.89))
            fold(CGPoint(x: 114, y: 70), CGPoint(x: 121, y: 52), color: HandoffStyle.ink.opacity(0.78))
            fold(CGPoint(x: 119, y: 49), CGPoint(x: 145, y: 78), color: HandoffStyle.ink.opacity(0.56))
        }
    }
}

private struct HandoffTaskPicker: View {
    let store: Store
    #if os(macOS)
    @Environment(AppEnvironment.self) private var env
    #endif
    @Query(filter: #Predicate<Block> { $0.trashID == nil && $0.kindRaw == "task" && !$0.isCompleted },
           sort: \Block.updatedAt, order: .reverse) private var tasks: [Block]
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var choice: UUID?

    var body: some View {
        if let choice { TaskHandoffSheet(taskID: choice) }
        else { picker }
    }

    private func available(_ task: Block) -> Bool {
        #if os(macOS)
        env.offersDraft(task) || env.handoffs.isOn && !env.handoffs.agents.isEmpty && env.handoffs.refusal(task) == nil
        #else
        store.canHandOff(task)
        #endif
    }

    private func choose(_ task: Block) {
        #if os(macOS)
        // Follow an explicit default. Automatic keeps the draft picker’s
        // existing “Work in a project” choice when both paths are available.
        if env.opensProjectChooser(task) {
            dismiss()
            env.handoffs.choose([task.id])
            return
        }
        #endif
        choice = task.id
    }

    private var picker: some View {
        let matches = tasks.lazy.filter { query.isEmpty || $0.text.localizedStandardContains(query) }
            .filter { available($0) }.prefix(50)
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Choose a task").font(HandoffStyle.title)
                Spacer()
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).handoffPress().handoffTarget()
                    .keyboardShortcut(.cancelAction)
            }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(HandoffStyle.muted)
                TextField("Search open tasks", text: $query).textFieldStyle(.plain)
                    .accessibilityIdentifier("handoffs.search")
            }
            .font(HandoffStyle.body).padding(12)
            .background(HandoffStyle.well, in: .rect(cornerRadius: 12))
            ScrollView {
                if matches.isEmpty {
                    Text(query.isEmpty ? "Create an open task first." : "No matching tasks.")
                        .font(HandoffStyle.body).foregroundStyle(HandoffStyle.muted).padding()
                }
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(matches), id: \.id) { task in
                        Button { choose(task) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(verbatim: task.text).font(HandoffStyle.label)
                                    Text(verbatim: store.list(id: task.listID)?.displayTitle ?? "List")
                                        .foregroundStyle(HandoffStyle.muted).font(HandoffStyle.meta)
                                }
                                Spacer()
                                Image(systemName: "chevron.forward").font(HandoffStyle.meta)
                            }
                            .multilineTextAlignment(.leading).padding(8)
                            .frame(minHeight: HandoffStyle.hit)
                            .contentShape(.rect)
                        }
                        .handoffPress()
                    }
                }
            }
        }
        .foregroundStyle(HandoffStyle.ink)
        .padding(22)
        #if os(macOS)
        .frame(width: 500, height: 450)
        #endif
        .background(HandoffStyle.paper)
    }
}
