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

    static func all(_ connection: ChatGPTConnection) -> [Self] {
        let jobs = connection.handoffs.values.map(Self.init)
        let plans = connection.planner.entries.values.map(Self.init)
        return (jobs + plans).sorted { $0.started > $1.started }
    }

    init(_ job: ChatGPTConnection.Handoff) {
        id = job.id
        taskID = job.request.taskID
        title = job.request.title
        started = job.started
        let agent = job.request.agent.rawValue
        switch job.state {
        case .running:
            group = .working
            symbol = "clock"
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
            action = "Review"
        case .result(let review):
            group = .ready
            symbol = job.request.action.symbol
            let count = review.result.sources.count
            let description = count > 0 ? "\(count) \(count == 1 ? "source" : "sources")" : job.label
            status = "\(agent) · \(description)"
            preview = review.result.tasks.isEmpty ? review.result.note : review.result.tasks.prefix(3).joined(separator: " · ")
            action = "Review"
        }
    }

    init(_ entry: HandoffPlanner.Entry) {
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
            group = count == 0 ? .suggestions : .needsYou
            symbol = brief.plan.intent.action?.symbol ?? "paperplane"
            let kind = brief.plan.intent.action?.name ?? "Suggestion"
            status = count == 0 ? "\(kind) · Ready to send" : "\(kind) · \(count) \(count == 1 ? "question" : "questions")"
            preview = brief.ask
            action = count == 0 ? "Review" : "Answer"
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
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    private var accent: Color {
        switch ticket.group {
        case .needsYou: scheme == .light ? Color(red: 0.43, green: 0.29, blue: 0.74) : Color(red: 0.77, green: 0.70, blue: 1)
        case .ready: scheme == .light ? Color(red: 0.1, green: 0.46, blue: 0.33) : Color(red: 0.5, green: 0.85, blue: 0.71)
        case .working, .suggestions: HandoffStyle.muted
        }
    }

    var body: some View {
        Button(action: open) {
            HStack(alignment: .center, spacing: 13) {
                if !type.isAccessibilitySize {
                    Image(systemName: ticket.symbol)
                        .font(.body.weight(.medium))
                        .frame(width: 38, height: 38)
                        .foregroundStyle(accent)
                        .background(accent.opacity(0.1), in: .circle)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: ticket.status)
                        .font(HandoffStyle.meta.weight(.medium))
                        .foregroundStyle(accent)
                    if !compact {
                        Text(verbatim: ticket.title)
                            .font(.body.weight(.semibold))
                            .lineLimit(type.isAccessibilitySize ? nil : 2)
                    }
                    Text(verbatim: ticket.preview)
                        .font(compact ? HandoffStyle.meta : HandoffStyle.body)
                        .foregroundStyle(HandoffStyle.muted)
                        .lineLimit(type.isAccessibilitySize ? nil : 2)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if !compact, !type.isAccessibilitySize {
                    Text(ticket.action)
                        .font(HandoffStyle.label)
                        .fixedSize()
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(HandoffStyle.ink.opacity(hovering ? 0.11 : 0.055), in: .capsule)
                } else {
                    Image(systemName: "chevron.forward").font(HandoffStyle.meta).foregroundStyle(HandoffStyle.muted)
                }
            }
            .foregroundStyle(HandoffStyle.ink)
            .multilineTextAlignment(.leading)
            .padding(compact ? 13 : 17)
            .background(compact ? HandoffStyle.well : HandoffStyle.paper, in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16).strokeBorder(hovering ? accent.opacity(0.5) : HandoffStyle.edge)
            }
            .contentShape(.rect(cornerRadius: 16))
        }
        .handoffPress()
        .onHover { hovering = $0 }
        .accessibilityHint("Opens this handoff")
        .accessibilityIdentifier(compact ? "detail.suggestion" : "handoffs.item")
    }
}
