//
//  InboxScreen.swift
//  OpenlistiOS
//

import SwiftUI

/// The Inbox as the 2030 canvas draws it (`PhoneInboxList`): the first of
/// the lists, opened as a document with the tray beside its name, "File 3
/// tasks" as its one ink button (Triage one by one), then the captures,
/// newest first, each with where and when it came in. Ticking one dwells
/// with Undo, a date offers other days, and the rest of a row opens it.
/// ⋯ selects several to file, date or clear at once, and opens the lists'
/// tasks without a date. What's snoozed waits at the end, each with the day
/// it's back. On an iPad as on a phone, "File N tasks" opens Filing
/// (`FilingScreen`), beside the sidebar as the Inbox's page.
struct InboxScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    /// On iPad the sidebar holds Settings; the gear would repeat it.
    @Environment(\.showsWorkspaceToolbar) private var showsWorkspaceToolbar
    /// Inbox folds are local to this view, independent of document folds.
    @State private var expanded: Set<UUID> = []

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            page(now: env.now)
        }
    }

    private func page(now: Date) -> some View {
        let closing = env.actions.closing
        let captures = Self.captures(in: library, closing: closing, now: now)
        let snoozed = library.snoozedInbox(now: now)
        // Oldest first, as triage deals it.
        let queue = library.inboxQueue(triage: env.triage, closing: closing, now: now)
        return list(now: now, captures: captures, snoozed: snoozed, queue: queue)
            .olSelectionScope(Self.selectionScope)
            // What's filed, ticked or trashed while selected leaves the selection.
            .onChange(of: (captures + snoozed).filter { !$0.isCompleted }.map(\.id)) { _, ids in
                env.selection.keep(Set(ids))
            }
    }

    /// The Inbox's page, as its selection knows it.
    static let selectionScope = PhoneRoute.inbox.screenIdentifier

    /// The page: Filing's button, the captures, what's snoozed and the
    /// Inbox's notes.
    private func list(now: Date, captures: [Block], snoozed: [Block], queue: [Block]) -> some View {
        let navigator = env.navigator
        let closing = env.actions.closing
        let outline = InboxTaskOutline(library: library)
        let rootIDs = Set((captures + snoozed).map(\.id))
        let toTriage = queue.count
        let kept = library.keptInbox(kept: library.kept(by: env.triage), now: now).count { !env.actions.isClosing($0.id) }
        // What No date would deal now; once all of it is set aside, what it
        // would deal again.
        let undatedLeft = library.undatedCount(triage: env.undatedTriage, closing: env.actions.closing, now: now)
        let undated = undatedLeft > 0 ? undatedLeft : library.undatedCount(kept: [], closing: env.actions.closing, now: now)
        let selectable = (captures + snoozed).filter { !$0.isCompleted }
        let notes = library.inbox.map { inbox in
            env.store.blocks(inList: inbox.id).filter {
                $0.kind == .paragraph && $0.trashID == nil && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        } ?? []
        let captureRows = captures.isEmpty ? [] : outline.rows(for: captures, rootIDs: rootIDs, expanded: expanded,
                                                               closing: closing, now: now)
        let snoozedRows = snoozed.isEmpty ? [] : outline.rows(for: snoozed, rootIDs: rootIDs, expanded: expanded,
                                                              closing: closing, now: now, includesSnoozed: true)
        return OLScreen(identifier: PhoneRoute.inbox.screenIdentifier) {
            VStack(alignment: .leading, spacing: 0) {
                OLPageBar {
                    if !env.isSidebarPlace(.inbox, showsSidebar: showsWorkspaceToolbar) {
                        OLRoundBackButton(env.backTitle(for: .inbox)) { navigator.pop() }
                    }
                } trailing: {
                    Menu {
                        Button("Select tasks", systemImage: "checkmark.circle") { env.selection.begin(in: Self.selectionScope) }
                            .disabled(selectable.isEmpty)
                            .accessibilityIdentifier("inbox.select")
                        if undated > 0 {
                            Button("\(undated) without a date in your lists", systemImage: "calendar") {
                                // Everything left was set aside this session: go over it again.
                                if undatedLeft == 0 { env.undatedTriage.reviewKept() }
                                navigator.open(.triage(.undated))
                            }
                            .accessibilityIdentifier("inbox.undated")
                        }
                        if toTriage == 0 && kept > 0 {
                            Button("Review what you skipped", systemImage: "arrow.uturn.backward") {
                                env.triage.reviewKept()
                                navigator.open(.triage(.inbox))
                            }
                            .accessibilityIdentifier("inbox.reviewKept")
                        }
                    } label: {
                        OLRoundGlyph(symbol: "ellipsis")
                    }
                    .buttonStyle(OLPressStyle())
                    .accessibilityLabel("More")
                    .accessibilityIdentifier("inbox.more")
                }
                HStack(spacing: 12) {
                    OLInboxMark(size: 34)
                    OLTitle("Inbox", size: 32)
                }
                .padding(.horizontal, OLMetrics.contentInset)
                .padding(.top, 18)
            }
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if captures.isEmpty && snoozed.isEmpty {
                    if env.awaitsFirstImport(library) {
                        OLLoadingState("Getting your lists from iCloud…")
                            .padding(.top, 80)
                    } else {
                        // The rows' ghost: what will be here, not a sentence about it.
                        OLSkeletonState(.rows(3), title: "Inbox is empty",
                                        message: "What you capture lands here, to file or schedule later.",
                                        actionTitle: "Capture something") { navigator.open(.capture(CaptureRequest())) }
                            .padding(.top, OLMetrics.headerGap)
                    }
                } else {
                    if toTriage > 0 {
                        // The screen's one ink button.
                        InboxFileButton(count: toTriage) { navigator.open(.triage(.inbox)) }
                            .padding(.horizontal, OLMetrics.contentInset)
                            .padding(.top, 16)
                    }
                    if !captures.isEmpty {
                        rows(captureRows, now: now)
                            .padding(.top, 18)
                    }
                    if !snoozed.isEmpty {
                        // Back by themselves on their day.
                        OLQuietHeader("Snoozed", symbol: "moon")
                            .padding(.top, 20)
                        rows(snoozedRows, now: now)
                            .padding(.top, 4)
                            .accessibilityIdentifier("inbox.snoozed")
                    }
                }
                PhoneOfflineLine()
                // Notes captured into the Inbox, each a white card.
                ForEach(notes) { note in
                    Text(note.text)
                        .font(OLFont.note)
                        .foregroundStyle(OL.mutedStrong)
                        .lineSpacing(4)
                        .padding(.vertical, 14)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(OL.Tint.panel.color, in: .rect(cornerRadius: OLMetrics.noteRadius, style: .continuous))
                        .padding(.horizontal, OLMetrics.contentInset)
                        .padding(.top, 14)
                        .accessibilityIdentifier("inbox.note")
                }
            }
            .environment(\.olRowDensity, .list)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The iPad's keys reach rows not drawn yet, the captures' and the
            // snoozed in one order.
            .padRowOrder((captureRows + snoozedRows).map { PadRowEntry(task: $0.task.id, scrollID: $0.id) })
        }
    }

    private func rows(_ rows: [InboxTaskOutline.Row], now: Date) -> some View {
        OLPageRows(rows, lined: false, lazy: true, depth: \.depth) { row, _ in
            PhoneTaskDisclosureRow(taskTitle: row.task.displayTitle, separator: .none, progress: row.progress,
                                   isExpanded: row.isExpanded, identifier: "inbox.disclosure.\(row.id)",
                                   toggle: row.progress == nil ? nil : { toggle(row.id) }, labelFont: .caption) {
                InboxRow(task: row.task, depth: row.depth, now: now)
            }
        }
    }

    private func toggle(_ id: UUID) {
        if !expanded.insert(id).inserted { expanded.remove(id) }
    }

    /// How many of `tasks` came in today, yesterday and before, by `now`'s days.
    static func ages(of tasks: [Block], now: Date, calendar: Calendar) -> [(title: String, count: Int)] {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        var counts = [0, 0, 0]
        for task in tasks {
            counts[task.createdAt >= today ? 0 : task.createdAt >= yesterday ? 1 : 2] += 1
        }
        return [("today", counts[0]), ("yesterday", counts[1]), ("earlier", counts[2])]
    }

    /// Open Inbox tasks and those dwelling, newest first, without what's
    /// snoozed past `now`'s day; a subtask goes with the open task above it,
    /// as its card does in triage.
    static func captures(in library: NextLibrary, closing: Set<UUID>, now: Date = .now) -> [Block] {
        library.tasks
            .filter { library.isInbox($0) && (!$0.isCompleted || closing.contains($0.id)) && !library.isUnderOpenTask($0) }
            .filter { !InboxPolicy.isSnoozed($0, now: now) }
            .sorted { $0.createdAt > $1.createdAt }
    }
}

private struct InboxRow: View {
    let task: Block
    let depth: Int
    let now: Date
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.olSelectionScope) private var selectionScope

    var body: some View {
        let closing = env.actions.isClosing(task.id)
        let details = metadata(closing: closing)
        let selection = env.selection
        let selecting = selection.isSelecting(in: selectionScope)
        let selectable = selecting && !task.isCompleted && !closing
        let picked = selectable && selection.contains(task.id)
        let select = { if selectable { selection.toggle(task.id) } }
        OLTaskChipRow(title: task.displayTitle,
                      state: PhoneTaskRow.check(for: task, closing: closing, now: now, calendar: env.settings.calendar),
                      starred: task.isFlagged && !task.isCompleted,
                      depth: depth, subtitle: details.subtitle, trailing: details.trailing,
                      onToggle: selecting ? select : { if env.navigator.lift == nil { env.actions.tick(task) } },
                      onOpen: selecting ? select : {
                          guard env.navigator.lift == nil else { return }
                          env.navigator.open(.taskDetail(task.id))
                      },
                      openHint: selecting ? "Selects the task" : "Opens the task",
                      dueControl: selecting ? nil : PhoneTaskRow.dueControl(for: task, trailing: details.trailing,
                                                                            closing: closing, style: .chip),
                      dwell: closing ? env.actions.dwells[task.id] : nil,
                      selectionMark: selectable ? picked : nil)
            .phoneRowSelection(task.id, picked: picked)
            .phoneTaskLift(task)
            // The iPad's drag and menu inside the swipe, so a held row lifts
            // into a drag rather than the swipe's pan.
            .padTaskRow(task)
            .phoneTaskSwipe(task)
            .phoneDropGap(task.id)
    }

    /// Passive capture and snooze details use the quieter subtitle style.
    private func metadata(closing: Bool) -> (subtitle: String?, trailing: OLTrailing?) {
        let calendar = env.settings.calendar
        if task.isCompleted {
            let completion = PhoneTaskRow.trailing(for: task, closing: closing, context: .list, now: now, calendar: calendar)
            return (nil, completion ?? .text("Done", tone: .done))
        }
        if let until = task.deferredUntil, InboxPolicy.isSnoozed(task, now: now, calendar: calendar) {
            let day = CompactText.day(until, now: now, calendar: calendar)
            return ("Snoozed until \(day)", nil)
        }
        if let due = CompactText.due(task.dueDate, includesTime: task.includesTime, now: now, calendar: calendar) {
            return (nil, .due(PhoneTaskRow.withTime(due, of: task, now: now, calendar: calendar),
                              hasTime: task.includesTime && due.tone != .late))
        }
        return (depth == 0 ? InboxScreen.source(of: task, now: now, calendar: calendar) : nil, nil)
    }
}

/// The Inbox's ink button: the tray, "File 3 tasks" and a chevron, on a
/// 48 pt capsule of the ink.
private struct InboxFileButton: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                OLTrayGlyph()
                    .foregroundStyle(OL.onAccent)
                    .frame(width: 18, height: 18)
                Text(count == 1 ? "File 1 task" : "File \(count) tasks")
                    .font(OLFont.button)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.numericText(value: Double(count)))
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(OL.onAccent)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background { Capsule().fill(OL.accent).olShadow(.float) }
            .contentShape(.capsule)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityHint("Files them one by one")
        .accessibilityIdentifier("inbox.triage")
    }
}

extension InboxScreen {
    /// Where and when a capture came in, "Share sheet · 2h ago", or when
    /// alone for one that didn't record where (PLAN.md, "Source").
    static func source(of task: Block, now: Date, calendar: Calendar) -> String {
        let minutes = Int(now.timeIntervalSince(task.createdAt) / 60)
        let days = CompactText.dayOffset(from: now, to: task.createdAt, calendar: calendar)
        let when = switch (minutes, days) {
        case (..<1, _): "Just now"
        case (..<60, 0): "\(minutes) min ago"
        case (_, 0): "\(minutes / 60)h ago"
        case (_, -1): "Yesterday"
        case (_, -6 ... -2): CompactText.weekday(task.createdAt, calendar: calendar)
        default: CompactText.day(task.createdAt, now: now, calendar: calendar)
        }
        return [task.source?.label, when].compactMap(\.self).joined(separator: " · ")
    }
}
