import Foundation

/// Only top-level captures count towards filing. A revealed subtask stays
/// beside its parent, even if it was added on a different day.
struct InboxContents {
    enum Group: String, CaseIterable {
        case today, earlier, reviewed, snoozed

        var title: String {
            switch self {
            case .today: "Added today"
            case .earlier: "Earlier"
            case .reviewed: "Reviewed"
            case .snoozed: "Snoozed"
            }
        }
    }

    struct Section: Identifiable {
        let id: Group
        let rows: [PhoneTaskOutline.Row]
    }

    let sections: [Section]
    let toFile: Int
    let hasDestinations: Bool
    let undated: Int
    let restartUndated: Bool

    var rows: [PhoneTaskOutline.Row] { sections.flatMap(\.rows) }

    init(library: NextLibrary, triage: TriageSession, undatedTriage: TriageSession,
         closing: Set<UUID>, expanded: Set<UUID>, now: Date, calendar: Calendar) {
        let kept = library.kept(by: triage)
        let captures = Self.captures(in: library, closing: closing, now: now)
        let snoozed = library.snoozedInbox(now: now)
        let rootIDs = Set((captures + snoozed).map(\.id))
        let outline = PhoneTaskOutline(library: library, listIDs: library.inboxIDs)
        let start = calendar.startOfDay(for: now)
        var groups = Dictionary(grouping: captures) { task -> Group in
            if kept.contains(task.id) { return .reviewed }
            return task.createdAt >= start ? .today : .earlier
        }
        groups[.snoozed] = snoozed
        sections = Group.allCases.compactMap { group in
            guard let tasks = groups[group], !tasks.isEmpty else { return nil }
            // A child promoted to a capture during completion dwell must not
            // also appear in its original branch. Undo restores the fold.
            let rows = outline.rows(for: tasks, expanded: expanded, closing: closing) {
                !rootIDs.contains($0.id) && (group == .snoozed || !InboxPolicy.isSnoozed($0, now: now))
            }
            return Section(id: group, rows: rows)
        }
        // Rows being ticked stay in place with Undo, outside the filing count.
        toFile = captures.count { !kept.contains($0.id) && !closing.contains($0.id) && !$0.isCompleted }
        hasDestinations = library.lists.contains { !$0.isSystemInbox }

        // An exhausted pass can be started again, without counting these
        // tasks from other lists as Inbox captures.
        let left = library.undatedCount(triage: undatedTriage, closing: closing, now: now)
        restartUndated = left == 0
        undated = left > 0 ? left : library.undatedCount(kept: [], closing: closing, now: now)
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

    /// Where and when a capture came in, "Share sheet · 2h ago", or when
    /// alone for one that didn't record where (DESIGN.md, "Source").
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
        return [task.inlineSource?.label, when].compactMap(\.self).joined(separator: " · ")
    }
}
