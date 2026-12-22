//
//  NextAgentReview.swift
//  openlist
//
//  Pending changes from a local connection, reviewed on demand.
//

import SwiftUI

/// A single disclosure on Today. Attribution is in History and the help
/// text. Keep and Undo are offered alongside the changes they affect.
struct NXAgentBanner: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nxNarrowPage) private var narrow
    let review: AgentReview
    let now: Date
    @Binding var expanded: Bool

    private var title: String {
        let count = review.changes.count
        return count == 1 ? "Review 1 change" : "Review \(count) changes"
    }

    var body: some View {
        let log = env.mcp.agentChanges
        let layout = narrow && expanded
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 6) {
            layout {
                Button {
                    withAnimation(NXMotion.state(style)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: NXGlyph.check, weight: .semibold))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                        Text(title)
                            .fixedSize()
                            .font(.system(size: NXType.body, weight: .semibold))
                            .foregroundStyle(NX.ink)
                            .contentTransition(NXMotion.number(style))
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                Text(review.breakdown)
                                Text("·")
                                Text(Self.ago(review.latest, now: now))
                            }
                            .fixedSize()
                            Text(Self.ago(review.latest, now: now)).fixedSize()
                            Color.clear.frame(width: 0, height: 0)
                        }
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: NXType.body))
                    .foregroundStyle(NX.textSecondary)
                    .frame(minHeight: 38)
                    .contentShape(.rect)
                }
                .buttonStyle(NXPressable(.dim))
                .help(review.summary)
                .accessibilityLabel(title)
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .accessibilityHint(review.summary)
                .accessibilityIdentifier("today.review")
                if expanded {
                    HStack(spacing: 12) {
                        if narrow { Spacer(minLength: 0) }
                        Button("Undo all") {
                            withAnimation(NXMotion.state(style)) { _ = log.undoAll() }
                        }
                        .buttonStyle(NXPressable(.dim))
                        .help("Undo all the changes in this review")
                        Button {
                            withAnimation(NXMotion.state(style)) { log.keep() }
                        } label: {
                            Text("Keep all")
                                .foregroundStyle(NX.onPrimary)
                                .frame(height: 28).padding(.horizontal, 12)
                                .background(NX.primaryButton, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(NXPressable(.lift))
                        .help("Keep these changes and close the review")
                    }
                    .padding(.bottom, narrow ? 6 : 0)
                }
            }
            .font(.system(size: NXType.body, weight: .semibold))
            .foregroundStyle(NX.ink)
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 2)
            .background(NX.rowHover, in: .rect(cornerRadius: 12))
            if let error = log.undoError {
                Text(error)
                    .font(.system(size: NXType.body))
                    .foregroundStyle(NX.deadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
            }
        }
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
            // A matching deadline already reads "Due today". Keep a
            // different day, Tonight or a time, which add information.
            let when = task?.when ?? change.whenAfter
            if let task, !task.isCompleted, when?.repeatsDeadline(task.deadline) == true {
                return (nil, nil)
            }
            return (nil, label(when, now: now))
        }
    }
}

/// One change in the expanded review. The task title has room for the
/// same date, deadline and completion controls as the rest of Today.
struct NXAgentRow: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nxNarrowPage) private var narrow
    let change: AgentChange
    let now: Date
    @State private var hovering = false

    var body: some View {
        let workbench = env.workbench
        let task = env.store.block(id: change.taskID).flatMap { $0.trashID == nil ? $0 : nil }
        let done = task?.isCompleted == true
        let action = "\(change.kind.verb.capitalized) by \(change.agent.isEmpty ? "an agent" : change.agent)"
        let words = NXAgentWords.when(change, task: task, now: now)
        HStack(spacing: 14) {
            NXCheckbox(filled: done, closing: workbench.closing[change.taskID],
                       title: task?.displayTitle ?? change.title, size: 20) {
                if task != nil { workbench.toggle(change.taskID) }
            }
            .disabled(task == nil)
            let content = narrow
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                : AnyLayout(HStackLayout(spacing: 14))
            content {
                NXStrikeText(text: task?.displayTitle ?? change.title, struck: done || task == nil, closing: false,
                             dimmed: done || task == nil, size: NXType.row, dimmedColor: NX.textSecondary, strikeColor: NX.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if task?.deadline != nil || words.before != nil || words.after != nil {
                    HStack(spacing: 10) {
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
                    }
                }
            }
            .padding(.vertical, narrow ? 6 : 0)
            Button {
                withAnimation(NXMotion.state(style)) { _ = env.mcp.agentChanges.undo(change.id) }
            } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: NXGlyph.row, weight: .medium))
            }
            .buttonStyle(NXIconButtonStyle(size: 30, radius: 9))
            .help("Undo change · \(action)")
            .accessibilityLabel("Undo change to \(task?.displayTitle ?? change.title)")
            .accessibilityHint(action)
        }
        .frame(minHeight: 42)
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
