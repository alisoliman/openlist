//
//  HandoffControls.swift
//  openlist
//

import SwiftUI

/// The same task and review, with the type, wells and controls of its host.
enum HandoffStyle {
    #if os(macOS)
    static let ink = NX.ink, muted = NX.textSecondary, paper = NX.surface
    static let well = NX.well, edge = NX.border, inverse = NX.onPrimary
    static let title = Font.system(size: NXType.largeTitle, weight: .bold)
    static let body = Font.system(size: NXType.subhead)
    static let label = Font.system(size: NXType.body, weight: .semibold)
    static let meta = Font.system(size: NXType.callout)
    static let hit: CGFloat = 32
    #else
    static let ink = OL.ink, muted = OL.muted, paper = OL.card
    static let well = OL.sunken, edge = OL.line, inverse = OL.onAccent
    static let title = Font.title2.bold()
    static let body = Font.body, label = OLFont.button, meta = OLFont.meta
    static let hit: CGFloat = 44
    #endif
}

extension View {
    /// Keep the touch area inside the button's label, including text-only actions.
    func handoffTarget() -> some View {
        #if os(iOS)
        frame(minWidth: HandoffStyle.hit, minHeight: HandoffStyle.hit).contentShape(.rect)
        #else
        self
        #endif
    }

    func handoffPress() -> some View {
        #if os(macOS)
        buttonStyle(NXPressable(.dim))
        #else
        buttonStyle(OLPressStyle())
        #endif
    }
}

struct HandoffPrimary: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(HandoffStyle.label)
            .foregroundStyle(HandoffStyle.inverse)
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            #if os(iOS)
            .frame(maxWidth: .infinity, minHeight: 50)
            #else
            .frame(minHeight: 38)
            #endif
            .background(HandoffStyle.ink, in: .capsule)
            .contentShape(.capsule)
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

/// A first-class action beside the other controls on an open task.
struct HandoffButton: View {
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: "paperplane")
                if !type.isAccessibilitySize { Text("Hand off") }
            }
            .font(HandoffStyle.label)
            .foregroundStyle(HandoffStyle.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(minHeight: HandoffStyle.hit)
            .background(HandoffStyle.well, in: .capsule)
            .contentShape(.capsule)
        }
        .handoffPress()
        .fixedSize(horizontal: true, vertical: false)
        .help("Hand off this task with your ChatGPT plan")
        .accessibilityLabel("Hand off")
        .accessibilityIdentifier("detail.handoff")
    }
}

struct HandoffStatusRow: View {
    let job: ChatGPTConnection.Handoff
    var onToday = false
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Group {
                    switch job.state {
                    case .running: ProgressView().controlSize(.small)
                    case .result: Image(systemName: job.request.action.symbol)
                    case .failed: Image(systemName: "exclamationmark.circle")
                    }
                }
                .font(HandoffStyle.body.weight(.medium))
                .frame(width: 22)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: onToday ? job.request.title : job.label)
                        .font(HandoffStyle.label)
                        .lineLimit(2)
                    Text(verbatim: job.request.agent.rawValue + " · " + (onToday ? job.label : job.request.action.rawValue))
                        .font(HandoffStyle.meta)
                        .foregroundStyle(HandoffStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(HandoffStyle.meta.weight(.semibold))
                    .foregroundStyle(HandoffStyle.muted)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(HandoffStyle.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(minHeight: HandoffStyle.hit)
            .background(HandoffStyle.well, in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .handoffPress()
        .accessibilityIdentifier(onToday ? "today.handoff" : "detail.handoffStatus")
    }
}

/// Today is also the way back to work sent from a task in another list.
struct TodayHandoffs: View {
    let connection: ChatGPTConnection
    @State private var selected: ChatGPTConnection.Handoff?

    var body: some View {
        VStack(spacing: 6) {
            ForEach(connection.handoffs.values.sorted { $0.started < $1.started }) { job in
                HandoffStatusRow(job: job, onToday: true) { selected = job }
            }
        }
        .sheet(item: $selected) { job in
            TaskHandoffSheet(taskID: job.request.taskID)
        }
    }
}

extension TaskHandoff.Action {
    var symbol: String {
        switch self {
        case .checklist: "checklist"
        case .research: "globe"
        case .enrich: "square.and.pencil"
        case .code: "chevron.left.forwardslash.chevron.right"
        }
    }

    var name: String {
        switch self {
        case .checklist: "Make a list"
        case .research: "Research"
        case .enrich: "Write a note"
        case .code: "Draft code"
        }
    }

    var summary: String {
        switch self {
        case .checklist: "Get steps for this task or new to-dos for its list."
        case .research: "Get an answer with sources. Search providers may receive queries about this task."
        case .enrich: "Get a draft, calculation or summary from the details you share."
        case .code: "Get code to review and copy. The agent can’t access your project or run changes."
        }
    }

    var example: String {
        switch self {
        case .checklist: "e.g. Keep it to five steps I can do this week"
        case .research: "e.g. Compare three options and include prices"
        case .enrich: "e.g. Draft a short email asking about availability"
        case .code: "e.g. Use Swift and include a test"
        }
    }

    var identifier: String {
        switch self {
        case .checklist: "checklist"
        case .research: "research"
        case .enrich: "enrich"
        case .code: "code"
        }
    }
}
