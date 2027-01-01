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
        let jobs = connection.handoffs.values.map { Self($0) }
        let plans = connection.planner.entries.values.filter(\.visibleInActivity).map(Self.init)
        return (jobs + plans).sorted { $0.started > $1.started }
    }

    /// The sidebar only shows status. In particular, don't parse a whole
    /// comparison or observe edits to its note to draw one line there.
    init(_ job: ChatGPTConnection.Handoff, includingPreview: Bool = true) {
        isProposal = false
        id = job.id
        taskID = job.request.taskID
        title = job.request.title
        started = job.started
        let agent = job.request.agent.rawValue
        switch job.state {
        case .running:
            group = job.needsAttention ? .needsYou : .working
            running = job
            symbol = job.needsAttention ? "exclamationmark.circle" : job.request.action.symbol
            status = job.runningLabel
            // Running work has no result to preview. Keep the original
            // instructions inside the request instead of repeating them.
            preview = ""
            action = "View"
        case .questions(let brief):
            group = .needsYou
            symbol = "questionmark.bubble"
            status = job.label
            preview = includingPreview ? brief.plan.questions.first?.label ?? brief.ask : ""
            action = "Reply"
        case .failed(let reason):
            group = .needsYou
            symbol = "exclamationmark.circle"
            status = "\(agent) · Stopped"
            preview = includingPreview ? reason.localizedDescription : ""
            action = "Details"
        case .result(let review):
            group = .ready
            symbol = job.request.action.symbol
            let count = review.result.sources.count
            let description = count > 0 ? "\(count) \(count == 1 ? "source" : "sources")" : job.label
            let kept = review.result.selection.count
            status = kept == 0 ? "\(agent) · \(description)" : "\(agent) · \(kept) selected"
            preview = includingPreview ? review.preview : ""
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
            status = "Checking the title"
            preview = ""
            action = "View"
        case .proposed(let brief):
            let count = brief.missing.count
            group = .suggestions
            symbol = brief.plan.intent.action?.symbol ?? "paperplane"
            let kind = brief.plan.intent.action?.name ?? "Suggestion"
            if count > 0 { status = "\(kind) · \(count) \(count == 1 ? "question" : "questions")" }
            else { status = brief.canSend ? "\(kind) · Ready to send" : "\(kind) · Request needed" }
            preview = brief.ask.isEmpty ? "Add a request before sending." : brief.ask
            action = brief.canSend ? "Review" : count == 0 ? "Edit" : "Answer"
        case .failed(let reason):
            group = .suggestions
            symbol = "exclamationmark.circle"
            status = "Suggestion unavailable"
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
            content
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
            NXHandoffRing(working: ticket.isWorking, yours: false, size: 16)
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
                HandoffAge(started: ticket.started)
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

/// A queued request can wait for hours. Its age is useful, but the
/// seconds ticking by don't say anything about progress.
private struct HandoffAge: View {
    let started: Date

    var body: some View {
        TimelineView(.everyMinute) { tick in
            #if os(macOS)
            Text(NXFormat.relative(started, now: tick.date))
            #else
            Text(CompactText.ago(started, now: tick.date))
            #endif
        }
        .font(HandoffStyle.meta)
        .foregroundStyle(HandoffStyle.muted)
        .fixedSize()
        .accessibilityLabel("Sent \(started, format: .dateTime.month(.abbreviated).day().hour().minute())")
    }
}

/// Only show the state we have actually observed. In particular, notifying
/// a dot does not mean it has picked up the work.
struct HandoffRunningStatus: View {
    let job: ChatGPTConnection.Handoff
    @Environment(\.dynamicTypeSize) private var type

    private var status: String {
        #if os(macOS)
        job.runningLabel
        #else
        job.label // The navigation title names the agent.
        #endif
    }

    var body: some View {
        HStack(spacing: 9) {
            if job.isWorking {
                #if os(macOS)
                NXHandoffRing(working: true, yours: false, size: 16)
                #else
                ProgressView().controlSize(.small).accessibilityHidden(true)
                #endif
            } else {
                Image(systemName: job.dot == .retry ? "exclamationmark.circle" : "clock")
                    .accessibilityHidden(true)
            }
            Text(status)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("handoff.working")
            if !type.isAccessibilitySize {
                Spacer(minLength: 0)
                HandoffAge(started: job.started)
            }
        }
        .font(HandoffStyle.label)
        .foregroundStyle(HandoffStyle.muted)
    }
}
