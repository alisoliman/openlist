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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Target: Identifiable {
        let id = UUID()
        var taskID: UUID?
    }

    private var connection: ChatGPTConnection { env.chatGPT }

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
        NXPageScroll(topMargin: NXShellMetrics.pageTop + NXShellMetrics.titleOffset) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Text("Handoffs")
                        .font(.system(size: NXType.pageTitle, weight: .bold))
                        .kerning(-NXType.pageTitle * 0.025)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if connection.connected, connection.hasWork || !connection.recent.isEmpty { newHandoff }
                }
                summary.padding(.top, 8)
                contents.padding(.top, 28)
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
                    if connection.connected, connection.hasWork || !connection.recent.isEmpty {
                        OLRoundButton("paperplane", label: "New handoff", identifier: "handoffs.new") { selected = Target() }
                    }
                }
                OLTitle("Handoffs").padding(.horizontal, OLMetrics.contentInset).padding(.top, 8)
                summary.padding(.horizontal, OLMetrics.contentInset).padding(.top, 6)
            }
        } content: {
            contents.padding(.horizontal, OLMetrics.contentInset).padding(.top, 24)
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

    private var summary: some View {
        Text(connection.hasWork ? connection.statusSummary : connection.recent.isEmpty ? "A place for work you delegate" : "You’re all caught up")
            .font(HandoffStyle.body)
            .foregroundStyle(HandoffStyle.muted)
            .accessibilityIdentifier("handoffs.summary")
    }

    private var contents: some View {
        let tickets = HandoffTicket.all(connection)
        return VStack(alignment: .leading, spacing: 26) {
            if let message = connection.workspaceNotice {
                Label(message, systemImage: "exclamationmark.triangle").font(HandoffStyle.body)
            }
            if !connection.connected {
                Text("Sign in again in Settings to continue.").font(HandoffStyle.body)
            }
            if tickets.isEmpty, connection.recent.isEmpty {
                empty
            } else {
                ForEach(HandoffTicket.Group.allCases, id: \.self) { group in
                    let items = tickets.filter { $0.group == group }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            section(group.rawValue, count: items.count)
                            ForEach(items) { ticket in
                                HandoffTicketRow(ticket: ticket) {
                                    selected = Target(taskID: ticket.taskID)
                                }
                                .contextMenu { menu(ticket) }
                            }
                        }
                    }
                }
                if !connection.recent.isEmpty { history }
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

    @ViewBuilder private func menu(_ ticket: HandoffTicket) -> some View {
        Button("Open task", systemImage: "arrow.up.forward.square") { openTask(ticket.taskID) }
        if let job = connection.handoffs[ticket.taskID], case .running = job.state {
            Button("Stop handoff", systemImage: "stop.circle", role: .destructive) { connection.discard(job) }
        } else if connection.planner.entries[ticket.taskID] != nil {
            Button("Dismiss suggestion", systemImage: "xmark") { connection.planner.dismiss(ticket.taskID) }
        }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            HandoffFlight().frame(width: 180, height: 100).accessibilityHidden(true)
            Text("Start with one task").font(HandoffStyle.title)
            Text(connection.planner.automatic
                 ? "When ChatGPT spots a way to help with a new task, you’ll see it here. You choose what to send."
                 : "Pick a task to research, plan or draft. Follow its progress here and decide what to keep.")
                .font(HandoffStyle.body)
                .foregroundStyle(HandoffStyle.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 340)
            if connection.connected { newHandoff.padding(.top, 8) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 30)
        .frame(maxWidth: .infinity)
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
            fold(CGPoint(x: 79, y: 32), CGPoint(x: 111, y: 45), color: .indigo.opacity(0.45))
            fold(CGPoint(x: 111, y: 45), CGPoint(x: 114, y: 70), color: .indigo.opacity(0.85))
            fold(CGPoint(x: 114, y: 70), CGPoint(x: 121, y: 52), color: HandoffStyle.ink.opacity(0.78))
            fold(CGPoint(x: 119, y: 49), CGPoint(x: 145, y: 78), color: .indigo.opacity(0.68))
        }
    }
}

private struct HandoffTaskPicker: View {
    let store: Store
    @Query(filter: #Predicate<Block> { $0.trashID == nil && $0.kindRaw == "task" && !$0.isCompleted },
           sort: \Block.updatedAt, order: .reverse) private var tasks: [Block]
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var choice: UUID?

    var body: some View {
        if let choice { TaskHandoffSheet(taskID: choice) }
        else { picker }
    }

    private var picker: some View {
        let matches = tasks.lazy.filter { query.isEmpty || $0.text.localizedStandardContains(query) }
            .filter { store.canHandOff($0) }.prefix(50)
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
                        Button { choice = task.id } label: {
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
