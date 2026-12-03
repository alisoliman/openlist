//
//  InboxScreen.swift
//  OpenlistiOS
//

import SwiftUI

/// The Inbox (mockup 07), a utility screen: how many are still to triage at
/// hero scale over a bar of how long they've waited, Triage one by one as
/// its one filled button, then the captures, newest first, each with how
/// long ago it came in (docs/design/ios-taste/B.md). Ticking one dwells
/// with Undo, a date offers other days, and the rest of a row opens it. Select picks
/// several to file, date or clear at once. What's snoozed waits at the end,
/// each with the day it's back. Under them, the lists' tasks without a date
/// open triage's No date pass.
struct InboxScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    /// On iPad the sidebar holds Settings; the gear would repeat it.
    @Environment(\.showsWorkspaceToolbar) private var showsWorkspaceToolbar
    @State private var isSelecting = false
    /// Inbox folds are local to this view, independent of document folds.
    @State private var expanded: Set<UUID> = []

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            page(now: env.now)
        }
    }

    private func page(now: Date) -> some View {
        let navigator = env.navigator
        let closing = env.actions.closing
        let captures = Self.captures(in: library, closing: closing, now: now)
        let snoozed = library.snoozedInbox(now: now)
        let outline = InboxTaskOutline(library: library)
        let rootIDs = Set((captures + snoozed).map(\.id))
        // Oldest first, as triage deals it.
        let queue = library.inboxQueue(triage: env.triage, closing: closing, now: now)
        let toTriage = queue.count
        let kept = library.keptInbox(kept: library.kept(by: env.triage), now: now).count { !env.actions.isClosing($0.id) }
        // What No date would deal now; once all of it is set aside, what it
        // would deal again.
        let undatedLeft = library.undatedCount(triage: env.undatedTriage, closing: env.actions.closing, now: now)
        let undated = undatedLeft > 0 ? undatedLeft : library.undatedCount(kept: [], closing: env.actions.closing, now: now)
        let selectable = (captures + snoozed).filter { !$0.isCompleted }
        return OLScreen(identifier: PhoneRoute.inbox.screenIdentifier) {
            OLTopBar {
                OLTitle("Inbox").padding(.leading, 10)
            } trailing: {
                HStack(spacing: 4) {
                    OLIconButton("checkmark.circle", label: "Select tasks", kind: .bare, iconSize: 22) { isSelecting = true }
                        .disabled(selectable.isEmpty)
                        .accessibilityHint(selectable.isEmpty ? "No open tasks to select" : "")
                        .accessibilityIdentifier("inbox.select")
                    if !showsWorkspaceToolbar {
                        OLIconButton("gearshape", label: "Settings", kind: .bare, iconSize: 22) { navigator.open(.settings) }
                            .accessibilityIdentifier("inbox.settings")
                    }
                }
            }
            .padding(.top, 4)
        } content: {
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
                InboxSummary(queue: queue, kept: kept, now: now, calendar: env.settings.calendar)
                    .padding(.top, 12)
                if toTriage > 0 || kept == 0 {
                    // The screen's one filled button.
                    Button { navigator.open(.triage(.inbox)) } label: {
                        OLPrimaryLabel("Triage one by one", block: true)
                    }
                    .olPrimaryButton(block: true)
                    .padding(.top, OLMetrics.headerGap)
                    .disabled(toTriage == 0 && captures.isEmpty)
                    .accessibilityIdentifier("inbox.triage")
                } else {
                    // Everything left was skipped this session: go over it again.
                    Button("Review what you skipped") {
                        env.triage.reviewKept()
                        navigator.open(.triage(.inbox))
                    }
                    .buttonStyle(.olOutline(block: true))
                    .padding(.top, OLMetrics.headerGap)
                    .accessibilityIdentifier("inbox.reviewKept")
                }
                if !captures.isEmpty {
                    rows(outline.rows(for: captures, rootIDs: rootIDs, expanded: expanded, closing: closing, now: now), now: now)
                        .padding(.top, OLMetrics.groupGap)
                }
                if !snoozed.isEmpty {
                    // Back by themselves on their day.
                    OLGroup("Snoozed") {
                        rows(outline.rows(for: snoozed, rootIDs: rootIDs, expanded: expanded, closing: closing,
                                          now: now, includesSnoozed: true), now: now)
                    }
                    .accessibilityIdentifier("inbox.snoozed")
                }
            }
            if undated > 0 {
                // Not the captures above, which have no date either.
                OLLinkRow("without a date in your lists", count: undated) {
                    // Everything left was set aside this session: go over it again.
                    if undatedLeft == 0 { env.undatedTriage.reviewKept() }
                    navigator.open(.triage(.undated))
                }
                .accessibilityHint("Triages them one by one")
                .accessibilityIdentifier("inbox.undated")
            }
        }
        .modifier(SelectMode(isSelecting: $isSelecting, listTitle: "Inbox", tasks: selectable))
    }

    private func rows(_ rows: [InboxTaskOutline.Row], now: Date) -> some View {
        OLCardRows(rows, lazy: true, depth: \.depth, shadow: .softCard) { row, separator in
            PhoneTaskDisclosureRow(taskTitle: row.task.displayTitle, separator: separator, progress: row.progress,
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

/// How much is waiting and how long it has: the count to triage at hero
/// scale, then a bar of the day each came in (today, yesterday, earlier),
/// warmer as it ages, with a legend of counts. Once all of it is set aside,
/// how many were.
private struct InboxSummary: View {
    let queue: [Block]
    let kept: Int
    let now: Date
    let calendar: Calendar
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize = OLFont.heroSize
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiates

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            figure
            if !queue.isEmpty {
                ages(InboxScreen.ages(of: queue, now: now, calendar: calendar))
            } else if kept > 0 {
                Text(kept == 1 ? "1 skipped for now." : "\(kept) skipped for now.")
                    .font(OLFont.meta)
                    .foregroundStyle(OL.muted)
            }
        }
    }

    /// "6 TO TRIAGE": one line of text, so it reads as one ("6 to triage")
    /// and the unit sits on the figure's baseline.
    private var figure: some View {
        let count = Text(queue.count.formatted())
            .font(OLFont.hero(size: min(heroSize, OLFont.heroMaxSize)))
            .foregroundStyle(OL.ink)
        let unit = Text("to triage").font(OLFont.unit).foregroundStyle(OL.muted)
        return Text("\(count) \(unit)")
            .contentTransition(.numericText(value: Double(queue.count)))
    }

    /// Today in Today's gold, yesterday in amber, earlier in the Inbox's
    /// copper: the collection's neighbours in order, never its brick, which
    /// would read as late.
    private func ages(_ ages: [(title: String, count: Int)]) -> some View {
        let tones = [OL.collection[3].text, OL.collection[2].text, OL.collection[1].text]
        let shown = ages.indices.filter { ages[$0].count > 0 }
        return VStack(alignment: .leading, spacing: 10) {
            OLCompositionBar(shown.map { index in
                OLCompositionBar.Segment(ages[index].title.capitalized, value: Double(ages[index].count), color: tones[index])
            }, label: "By day captured", showsLegend: false)
            // With Differentiate Without Color the bar shows its own legend,
            // with each part's shape.
            if !differentiates {
                OLFlowLayout(spacing: 14, lineSpacing: 6) {
                    ForEach(shown, id: \.self) { index in
                        HStack(spacing: 5) {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(tones[index])
                            Text("\(Text(ages[index].count.formatted()).fontWeight(.semibold).foregroundStyle(OL.ink)) \(ages[index].title)")
                                .foregroundStyle(OL.muted)
                                .monospacedDigit()
                        }
                        .font(OLFont.meta)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("By day captured")
        .accessibilityValue(shown.map { "\(ages[$0].count) \(ages[$0].title)" }.joined(separator: ", "))
    }
}

private struct InboxRow: View {
    let task: Block
    let depth: Int
    let now: Date
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let closing = env.actions.isClosing(task.id)
        let details = metadata(closing: closing)
        OLTaskChipRow(title: task.displayTitle,
                      state: PhoneTaskRow.check(for: task, closing: closing, now: now, calendar: env.settings.calendar),
                      priority: task.isCompleted ? .none : task.priority,
                      depth: depth, subtitle: details.subtitle, emphasizesTitle: true, trailing: details.trailing,
                      onToggle: { env.actions.toggle(task) },
                      onOpen: { env.navigator.open(.taskDetail(task.id)) },
                      dueControl: PhoneTaskRow.dueMenu(for: task, trailing: details.trailing, closing: closing, style: .chip))
            .contextMenu { PhoneTaskMenu(task: task) }
            .phoneTaskSwipe(task)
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
            return (nil, .due(due))
        }
        return (CompactText.age(of: task.createdAt, now: now), nil)
    }
}
