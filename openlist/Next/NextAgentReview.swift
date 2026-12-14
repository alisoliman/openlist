//
//  NextAgentReview.swift
//  openlist
//
//  Agent changes on Today (MacAgentReview): what an agent did through the
//  local MCP connection, in a white banner with Undo all and Keep, its
//  tasks first with a "✦ Claude" badge, a moved day as "Today → Tue 8",
//  and an Undo each.
//

import SwiftUI

/// The banner: "Claude added 3 tasks and moved 1", through the local
/// connection, when, and that each can be undone; Undo all and Keep.
struct NXAgentBanner: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let review: AgentReview
    let now: Date

    var body: some View {
        let log = env.mcp.agentChanges
        HStack(spacing: 16) {
            Image(systemName: "sparkle")
                .font(.system(size: NXGlyph.bar, weight: .semibold))
                .foregroundStyle(NX.ink)
                .frame(width: 40, height: 40)
                .background(NX.ink(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .symbolEffect(.bounce, value: review.changes.count)
                .symbolEffectsRemoved(!style.slides)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(review.summary)
                    .font(.system(size: NXType.row, weight: .semibold))
                    .foregroundStyle(NX.ink)
                    .contentTransition(NXMotion.number(style))
                    .animation(NXMotion.state(style), value: review.summary)
                if let error = log.undoError {
                    Text(error).font(.system(size: NXType.body)).foregroundStyle(NX.deadline)
                } else {
                    Text("Through the local connection · \(Self.ago(review.latest, now: now)) · each one can be undone")
                        .font(.system(size: NXType.body))
                        .foregroundStyle(NX.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                withAnimation(NXMotion.state(style)) { _ = log.undoAll() }
            } label: {
                Text("Undo all").font(.system(size: NXType.body, weight: .semibold)).foregroundStyle(NX.ink)
                    .frame(height: 36).padding(.horizontal, 14)
                    .background(NX.ink(0.06), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(NXPressable(.dim))
            .help("Put back everything the agent changed")
            Button {
                withAnimation(NXMotion.state(style)) { log.keep() }
            } label: {
                Text("Keep").font(.system(size: NXType.body, weight: .semibold)).foregroundStyle(NX.onPrimary)
                    .frame(height: 36).padding(.horizontal, 16)
                    .background(NX.primaryButton, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(NXPressable(.lift))
            .help("Keep these changes")
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .background(NX.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: NX.edgeShadow, radius: 1, y: 1)
        .shadow(color: NX.raisedShadow.opacity(0.6), radius: 16, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Agent changes")
    }

    /// "2 min ago", "just now", "1 h ago".
    static func ago(_ date: Date?, now: Date) -> String {
        guard let date else { return "just now" }
        let minutes = Int(now.timeIntervalSince(date) / 60)
        switch minutes {
        case ..<1: return "just now"
        case ..<60: return "\(minutes) min ago"
        case ..<(24 * 60): return "\(minutes / 60) h ago"
        default: return date.formatted(.dateTime.weekday(.abbreviated).day())
        }
    }
}

/// What a change did to a task's day, as its row says it: the day it's
/// on, "Today → Tue 8" for a move, Done or Trash.
enum NXAgentWords {
    /// The words for a day, or nil when there's no day and it isn't Someday.
    static func label(_ when: TaskWhen?, now: Date) -> String? {
        guard let when, when.hasDay || when.isSomeday else { return nil }
        return when.label(now: now)
    }

    static func when(_ change: AgentChange, task: Block?, now: Date) -> (before: String?, after: String?) {
        switch change.kind {
        case .trashed: return (nil, "Moved to Trash")
        case .completed: return (nil, "Done")
        case .moved:
            // The model's own words, "Someday" for Someday; a side with no
            // day says nothing rather than "No date".
            let after = label(task?.when ?? change.whenAfter, now: now)
            let before = label(change.whenBefore, now: now)
            return before == after ? (nil, after) : (before, after)
        case .added, .edited:
            return (nil, label(task?.when ?? change.whenAfter, now: now))
        }
    }
}

/// A task the agent changed, first on Today while the review is open: its
/// ring, title, day, the agent's badge and Undo.
struct NXAgentRow: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let change: AgentChange
    let now: Date
    @State private var hovering = false

    var body: some View {
        let workbench = env.workbench
        let task = env.store.block(id: change.taskID).flatMap { $0.trashID == nil ? $0 : nil }
        let done = task?.isCompleted == true
        let words = NXAgentWords.when(change, task: task, now: now)
        HStack(spacing: 14) {
            NXCheckbox(filled: done, closing: workbench.closing[change.taskID],
                       title: task?.displayTitle ?? change.title, size: 20) {
                if task != nil { workbench.toggle(change.taskID) }
            }
            .disabled(task == nil)
            NXStrikeText(text: task?.displayTitle ?? change.title, struck: done || task == nil, closing: false,
                         dimmed: done || task == nil, size: NXType.row, dimmedColor: NX.textSecondary, strikeColor: NX.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let task { NXRowDeadline(task: task, now: now) }
            if words.before != nil || words.after != nil {
                HStack(spacing: 4) {
                    if let before = words.before {
                        Text(before).strikethrough()
                        if words.after != nil {
                            Image(systemName: "arrow.right").font(.system(size: NXGlyph.check, weight: .semibold))
                        }
                    }
                    if let after = words.after { Text(after) }
                }
                .font(.system(size: NXType.body))
                .foregroundStyle(NX.textSecondary)
                .lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(words.before.map { before in words.after.map { "Moved from \(before) to \($0)" } ?? "Moved from \(before)" }
                                    ?? words.after ?? "")
            }
            HStack(spacing: 4) {
                Image(systemName: "sparkle").font(.system(size: NXGlyph.check, weight: .semibold))
                Text(change.agent.isEmpty ? "Agent" : change.agent)
            }
            .font(.system(size: NXType.caption, weight: .semibold))
            .foregroundStyle(NX.icon)
            .frame(height: 22)
            .padding(.horizontal, 8)
            .background(NX.ink(0.06), in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(change.kind.verb.capitalized) by \(change.agent.isEmpty ? "an agent" : change.agent)")
            Button {
                withAnimation(NXMotion.state(style)) { _ = env.mcp.agentChanges.undo(change.id) }
            } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: NXGlyph.row, weight: .medium))
            }
            .buttonStyle(NXIconButtonStyle(size: 30, radius: 9))
            .help("Undo this")
            .accessibilityLabel("Undo this")
        }
        .frame(height: 46)
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .background(hovering ? NX.rowRaised : NX.rowHover, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .animation(NXMotion.hover, value: hovering)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if task != nil { workbench.inspect(change.taskID) } }
        .contextMenu { if task != nil { NXTaskMenu(ids: [change.taskID]) } }
        .accessibilityElement(children: .contain)
        .id(change.id)
    }
}

/// Under Today while a review is open.
struct NXAgentFootnote: View {
    var body: some View {
        Text("Agents only reach Openlist through the connection you turned on in Settings › Agents. Nothing leaves this Mac.")
            .font(.system(size: NXType.body))
            .foregroundStyle(NX.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
