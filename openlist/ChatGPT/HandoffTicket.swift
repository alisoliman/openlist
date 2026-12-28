//
//  HandoffTicket.swift
//  openlist
//

import SwiftUI

struct HandoffBadge: View {
    let connection: ChatGPTConnection
    var body: some View {
        let count = connection.attentionCount
        if count > 0 {
            Text(count > 99 ? "99+" : String(count))
                .font(HandoffStyle.meta.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(HandoffStyle.inverse)
                .padding(.horizontal, 5)
                .frame(minWidth: 19, minHeight: 19)
                .background(HandoffStyle.ink, in: .capsule)
                .accessibilityHidden(true)
        } else if connection.runningCount > 0 {
            Image(systemName: "clock")
                .font(HandoffStyle.meta)
                .foregroundStyle(HandoffStyle.ink)
                .padding(3)
                .background(HandoffStyle.well, in: .circle)
                .accessibilityHidden(true)
        }
    }
}

struct HandoffTicket: Identifiable {
    enum Group: String, CaseIterable {
        case needsYou = "Needs you"
        case ready = "Ready to review"
        case working = "In progress"
        case suggestions = "Suggestions"
    }

    let id: UUID
    let taskID: UUID
    let title: String
    let started: Date
    let group: Group
    let symbol: String
    let status: String
    let preview: String
    let action: String
    let isProposal: Bool
    var running: ChatGPTConnection.Handoff?
    #if os(macOS)
    var coding: Handoff?
    var codingSuggestion = false
    #endif

    static func all(_ connection: ChatGPTConnection) -> [Self] {
        let jobs = connection.handoffs.values.map(Self.init)
        let plans = connection.planner.entries.values.map(Self.init)
        return (jobs + plans).sorted { $0.started > $1.started }
    }

    init(_ job: ChatGPTConnection.Handoff) {
        isProposal = false
        id = job.id
        taskID = job.request.taskID
        title = job.request.title
        started = job.started
        let agent = job.request.agent.rawValue
        switch job.state {
        case .running:
            group = .working
            running = job
            symbol = job.request.action.symbol
            status = job.dot == nil ? "\(agent) · \(job.label)" : job.label
            preview = job.request.instructions.split(separator: "\n").first.map(String.init) ?? job.request.action.name
            action = "View"
        case .questions(let brief):
            group = .needsYou
            symbol = "questionmark.bubble"
            status = job.label
            preview = brief.plan.questions.first?.label ?? brief.ask
            action = "Reply"
        case .failed(let reason):
            group = .needsYou
            symbol = "exclamationmark.circle"
            status = "\(agent) · Stopped"
            preview = reason.localizedDescription
            action = "Details"
        case .result(let review):
            group = .ready
            symbol = job.request.action.symbol
            let count = review.result.sources.count
            let description = count > 0 ? "\(count) \(count == 1 ? "source" : "sources")" : job.label
            status = "\(agent) · \(description)"
            let summary = review.result.tasks.isEmpty ? review.result.editableNote : review.result.tasks.prefix(3).joined(separator: " · ")
            let excerpt = summary.prefix(220).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            preview = summary.dropFirst(220).isEmpty ? excerpt : excerpt + "…"
            action = "Review"
        }
    }

    init(_ entry: HandoffPlanner.Entry) {
        isProposal = true
        id = entry.id
        taskID = entry.candidate.taskID
        title = entry.candidate.title
        started = entry.created
        switch entry.phase {
        case .checking:
            group = .working
            symbol = "clock"
            status = "Looking for a way to help"
            preview = "Checking the title only"
            action = "View"
        case .proposed(let brief):
            let count = brief.missing.count
            group = brief.canSend ? .suggestions : .needsYou
            symbol = brief.plan.intent.action?.symbol ?? "paperplane"
            let kind = brief.plan.intent.action?.name ?? "Suggestion"
            if count > 0 { status = "\(kind) · \(count) \(count == 1 ? "question" : "questions")" }
            else { status = brief.canSend ? "\(kind) · Ready to send" : "\(kind) · Request needed" }
            preview = brief.ask.isEmpty ? "Add a request before sending." : brief.ask
            action = brief.canSend ? "Review" : count == 0 ? "Edit" : "Answer"
        case .failed(let reason):
            group = .needsYou
            symbol = "exclamationmark.circle"
            status = "Couldn’t suggest a handoff"
            preview = reason.localizedDescription
            action = "Check"
        case .noMatch:
            group = .suggestions
            symbol = "paperplane"
            status = "Choose a handoff"
            preview = "No suggestion for this task."
            action = "Choose"
        }
    }
}

/// A short, concrete preview makes a result recognizable without opening
/// it. Only a task's own detail and the Handoffs page host these rows.
struct HandoffTicketRow: View {
    let ticket: HandoffTicket
    var compact = false
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var type
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 12) {
                content
                if !compact, let running = ticket.running {
                    HandoffProgressLine(job: running)
                        #if os(macOS)
                        .padding(.leading, type.isAccessibilitySize ? 0 : 34)
                        #endif
                }
            }
            .foregroundStyle(HandoffStyle.ink)
            .multilineTextAlignment(.leading)
            .padding(compact ? 13 : 16)
            .background(compact ? HandoffStyle.well : .clear, in: .rect(cornerRadius: 14))
            .background(HandoffStyle.ink.opacity(hovering ? 0.045 : 0))
            .contentShape(.rect)
        }
        .handoffPress()
        .onHover { hovering = $0 }
        .accessibilityHint("Opens this handoff")
        .accessibilityIdentifier(compact ? (ticket.isProposal ? "detail.suggestion" : "detail.handoffStatus") : "handoffs.item")
    }

    @ViewBuilder private var preview: some View {
        #if os(macOS)
        if let coding = ticket.coding, !coding.isYours { NXHandoffLine(handoff: coding) }
        else { Text(verbatim: ticket.preview) }
        #else
        Text(verbatim: ticket.preview)
        #endif
    }

    private var title: some View {
        Text(verbatim: ticket.title)
            .font(HandoffStyle.label)
            .lineLimit(type.isAccessibilitySize ? nil : 2)
    }

    private var status: some View {
        Text(verbatim: ticket.status)
            .font(compact ? HandoffStyle.label : HandoffStyle.meta)
            .foregroundStyle(compact ? HandoffStyle.ink : HandoffStyle.muted)
    }

    @ViewBuilder private var identity: some View {
        if compact {
            status
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    title
                    status
                }
                .fixedSize()
                VStack(alignment: .leading, spacing: 4) {
                    title
                    status
                }
            }
        }
    }

    @ViewBuilder private var symbol: some View {
        #if os(macOS)
        if ticket.group == .working {
            let pickedUp = ticket.running?.dot.map { $0 == .claimed } ?? true
            NXHandoffRing(working: ticket.coding?.isWorking ?? pickedUp, yours: false, size: 16)
        } else {
            Image(systemName: ticket.symbol)
        }
        #else
        Image(systemName: ticket.symbol)
        #endif
    }

    private var content: some View {
        HStack(alignment: .center, spacing: 12) {
            if !type.isAccessibilitySize {
                symbol
                    .font(.body.weight(.medium))
                    .frame(width: 22, height: 22)
                    .foregroundStyle(ticket.group == .needsYou ? HandoffStyle.ink : HandoffStyle.muted)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                identity
                if !ticket.preview.isEmpty {
                    preview
                        .font(compact ? HandoffStyle.meta : HandoffStyle.body)
                        .foregroundStyle(HandoffStyle.muted)
                        .lineLimit(type.isAccessibilitySize ? nil : 2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if ticket.group == .working, !type.isAccessibilitySize {
                Text(ticket.started, style: .timer)
                    .font(HandoffStyle.meta)
                    .foregroundStyle(HandoffStyle.muted)
                    .monospacedDigit()
                    .fixedSize()
                    .accessibilityHidden(true)
            } else if !compact, !type.isAccessibilitySize {
                Text(ticket.action)
                    .font(HandoffStyle.label)
                    .fixedSize()
                    .foregroundStyle(ticket.group == .needsYou ? HandoffStyle.ink : HandoffStyle.muted)
            } else {
                Image(systemName: "chevron.forward").font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
            }
        }
    }
}

/// Show only observed transitions. Time spent waiting never advances this
/// line, and a delivered event isn't treated as a claim by the dot.
struct HandoffProgressLine: View {
    let job: ChatGPTConnection.Handoff
    @Environment(\.dynamicTypeSize) private var type

    private var current: Int {
        switch job.dot {
        case .queued, .retry: 0
        case .notified: 1
        case .claimed: 2
        case nil:
            switch job.stage {
            case .contacting: 0
            case .working, .searching: 1
            case .drafting: 2
            }
        }
    }

    private var labels: [String] {
        if job.dot != nil {
            if job.dot == .notified { return ["Queued", "Notified", "Picked up", "Review"] }
            return [job.dot == .retry ? "Waiting" : "Queued", "Picked up", "Working", "Review"]
        }
        let work = job.request.action == .research ? "Research" : "Working"
        return [current == 0 ? "Sending" : "Sent", work, "Draft", "Review"]
    }

    var body: some View {
        Group {
            if type.isAccessibilitySize {
                step(current)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        ForEach(labels.indices, id: \.self) { i in
                            if i > 0 { trail(past: i <= current) }
                            step(i).fixedSize()
                        }
                    }
                    step(current)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HandoffStyle.well, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current step, \(labels[current])")
    }

    private func step(_ i: Int) -> some View {
        HStack(spacing: 5) {
            if i == current {
                Image(systemName: "paperplane.fill")
            } else if i < current {
                Image(systemName: "checkmark")
            }
            Text(labels[i])
                .fontWeight(i == current ? .semibold : .regular)
        }
        .font(HandoffStyle.meta)
        .foregroundStyle(i == current ? HandoffStyle.ink : HandoffStyle.muted)
    }

    private func trail(past: Bool) -> some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: 1))
            path.addLine(to: CGPoint(x: size.width, y: 1))
            context.stroke(path, with: .color(HandoffStyle.muted.opacity(past ? 0.6 : 0.4)),
                           style: .init(lineWidth: 1.5, lineCap: .round, dash: past ? [] : [1, 5]))
        }
        .frame(minWidth: 10, maxWidth: .infinity)
        .frame(height: 2)
    }
}
