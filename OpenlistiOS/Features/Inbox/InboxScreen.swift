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
/// it's back.
///
/// On a window wide enough for two columns (an iPad's, either way up), the
/// Inbox triages in place: the rows on the left, and on the right the
/// picked one's triage card, its choices and decisions, as Triage deals it
/// (`InboxTriagePane`). The first still to triage is picked as it opens, a
/// tap on a row picks it, and each decision moves on to the next still to
/// triage, so the page is the pass and Triage one by one isn't needed.
struct InboxScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    /// On iPad the sidebar holds Settings; the gear would repeat it.
    @Environment(\.showsWorkspaceToolbar) private var showsWorkspaceToolbar
    @State private var isSelecting = false
    /// Inbox folds are local to this view, independent of document folds.
    @State private var expanded: Set<UUID> = []
    /// The page's width, for whether the rows and the card stand side by side.
    @State private var width: CGFloat = 0
    /// The row picked beside the card, by a tap or a decision moving on;
    /// nil for the first still to triage.
    @State private var picked: UUID?
    /// The rows' column's top bar's height, and how far under it the first
    /// row stands: where the card beside them starts, level with that row.
    @State private var barHeight: CGFloat = 0
    @State private var rowsTop: CGFloat = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            page(now: env.now)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    }

    /// The least width that sets the rows and the card side by side: the
    /// rows at `listWidth`'s least, a hairline, and the card's least. An
    /// iPad's window holds it either way up, beside the sidebar too; a task
    /// opened in a column beside the page takes it away.
    static let splitWidth: CGFloat = minListWidth + 1 + InboxTriagePane.minWidth
    private static let minListWidth: CGFloat = 340
    private static let maxListWidth: CGFloat = 420

    /// The rows' column in a page `width` wide: a phone's measure, a little
    /// under half the page, the card taking the rest.
    static func listWidth(in width: CGFloat) -> CGFloat {
        min(maxListWidth, max(minListWidth, (width * 0.45).rounded()))
    }

    private func page(now: Date) -> some View {
        let closing = env.actions.closing
        let captures = Self.captures(in: library, closing: closing, now: now)
        let snoozed = library.snoozedInbox(now: now)
        // Oldest first, as triage deals it.
        let queue = library.inboxQueue(triage: env.triage, closing: closing, now: now)
        let splits = showsWorkspaceToolbar && width >= Self.splitWidth && !(captures.isEmpty && snoozed.isEmpty)
        return Group {
            if splits {
                let card = card(captures: captures, snoozed: snoozed, queue: queue, closing: closing)
                HStack(spacing: 0) {
                    list(now: now, captures: captures, snoozed: snoozed, queue: queue, beside: true, picked: card?.id)
                        .frame(width: Self.listWidth(in: width))
                    Rectangle()
                        .fill(OL.line)
                        .frame(width: 1)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                    InboxTriagePane(card: card, queue: queue,
                                    top: rowsTop > 0 ? OLMetrics.screenTop + barHeight + rowsTop : 0) { decided in
                        picked = Self.next(after: decided.id, in: captures, queue: queue)
                    }
                }
            } else {
                list(now: now, captures: captures, snoozed: snoozed, queue: queue, beside: false, picked: nil)
            }
        }
        .modifier(SelectMode(isSelecting: $isSelecting, listTitle: "Inbox",
                             tasks: (captures + snoozed).filter { !$0.isCompleted }))
    }

    /// The card beside the rows: the row picked, while it's still an open
    /// task of the Inbox's, else the first still to triage in the rows'
    /// order, else none: the pass is done.
    private func card(captures: [Block], snoozed: [Block], queue: [Block], closing: Set<UUID>) -> Block? {
        if let picked, let task = (captures + snoozed).first(where: { $0.id == picked }),
           !task.isCompleted, !closing.contains(task.id) {
            return task
        }
        let waiting = Set(queue.map(\.id))
        return captures.first { waiting.contains($0.id) }
    }

    /// The row to pick once a decision is made on `decided`: the next one
    /// down still to triage, else the first, else none.
    static func next(after decided: UUID, in captures: [Block], queue: [Block]) -> UUID? {
        let waiting = Set(queue.map(\.id)).subtracting([decided])
        let order = captures.filter { waiting.contains($0.id) || $0.id == decided }
        let after = order.drop { $0.id != decided }.dropFirst()
        return (after.first ?? order.first { $0.id != decided })?.id
    }

    /// The page, or `beside` the card, the rows' column: with the card
    /// there it drops Triage one by one, whose job the card does, a tap on a
    /// row picks it, and the row `picked` is lit.
    private func list(now: Date, captures: [Block], snoozed: [Block], queue: [Block],
                      beside: Bool, picked: UUID?) -> some View {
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
        let pick: ((Block) -> Void)? = beside ? { self.picked = $0.id } : nil
        return OLScreen(identifier: PhoneRoute.inbox.screenIdentifier) {
            VStack(alignment: .leading, spacing: 0) {
                OLPageBar {
                    if !env.isSidebarPlace(.inbox, showsSidebar: showsWorkspaceToolbar) {
                        OLRoundBackButton(env.backTitle(for: .inbox)) { navigator.pop() }
                    }
                } trailing: {
                    Menu {
                        Button("Select tasks", systemImage: "checkmark.circle") { isSelecting = true }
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
                    .buttonStyle(OLPressStyle(scale: 0.96))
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
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { barHeight = $0 }
        } content: {
            // One column, so the first row's place in it holds still as it
            // scrolls.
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
                    if !beside, toTriage > 0 {
                        // The screen's one ink button; beside the rows the
                        // card is the pass.
                        InboxFileButton(count: toTriage) { navigator.open(.triage(.inbox)) }
                            .padding(.horizontal, OLMetrics.contentInset)
                            .padding(.top, 16)
                    }
                    if !captures.isEmpty {
                        rows(outline.rows(for: captures, rootIDs: rootIDs, expanded: expanded, closing: closing, now: now),
                             now: now, picked: picked, pick: pick)
                            .modifier(FirstRowTop(measures: beside) { rowsTop = $0 })
                            .padding(.top, 18)
                    }
                    if !snoozed.isEmpty {
                        // Back by themselves on their day.
                        OLQuietHeader("Snoozed", symbol: "moon")
                            .padding(.top, 20)
                        rows(outline.rows(for: snoozed, rootIDs: rootIDs, expanded: expanded, closing: closing,
                                          now: now, includesSnoozed: true), now: now, picked: picked, pick: pick)
                            .modifier(FirstRowTop(measures: beside && captures.isEmpty) { rowsTop = $0 })
                            .padding(.top, 4)
                            .accessibilityIdentifier("inbox.snoozed")
                    }
                }
            }
            .environment(\.olRowDensity, .list)
            .frame(maxWidth: .infinity, alignment: .leading)
            .coordinateSpace(.named(FirstRowTop.space))
        }
    }

    /// `pick`: beside the card, what a tap on a row does instead of opening
    /// it; the row `picked` is lit.
    private func rows(_ rows: [InboxTaskOutline.Row], now: Date, picked: UUID?, pick: ((Block) -> Void)?) -> some View {
        OLPageRows(rows, lined: false, lazy: true, depth: \.depth) { row, _ in
            PhoneTaskDisclosureRow(taskTitle: row.task.displayTitle, separator: .none, progress: row.progress,
                                   isExpanded: row.isExpanded, identifier: "inbox.disclosure.\(row.id)",
                                   toggle: row.progress == nil ? nil : { toggle(row.id) }, labelFont: .caption) {
                InboxRow(task: row.task, depth: row.depth, now: now, isPicked: row.id == picked, pick: pick)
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

/// Where the first row's card stands in the rows' column, for the triage
/// card beside it to line up with: measured in the column, so it holds
/// still as the rows scroll.
private struct FirstRowTop: ViewModifier {
    nonisolated static let space = "inbox.rows"
    let measures: Bool
    let update: (CGFloat) -> Void

    func body(content: Content) -> some View {
        if measures {
            content.onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.space)).minY }) { update($0) }
        } else {
            content
        }
    }
}

/// How much is waiting and how long it has: the count to triage at hero
/// scale, then a bar of the day each came in (today, yesterday, earlier),
/// stronger as it ages, with a legend of counts. Once all of it is set aside,
/// how many were.
private struct InboxSummary: View {
    let queue: [Block]
    let kept: Int
    let now: Date
    let calendar: Calendar
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize = OLFont.heroSize
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiates
    @Environment(\.colorSchemeContrast) private var contrast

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

    /// Ink at three strengths, the oldest the strongest in every appearance:
    /// waiting longer reads as weighing more, without red, which means late,
    /// and nothing in the Inbox is late. With Increase Contrast the bar is
    /// taller, each part with its count inside.
    private func ages(_ ages: [(title: String, count: Int)]) -> some View {
        let tones = InboxAgeTone.all.map(\.fill)
        let shown = ages.indices.filter { ages[$0].count > 0 }
        return VStack(alignment: .leading, spacing: 10) {
            if contrast == .increased {
                InboxAgeBar(parts: shown.map { (count: ages[$0].count, tone: InboxAgeTone.all[$0]) })
            } else {
                OLCompositionBar(shown.map { index in
                    OLCompositionBar.Segment(ages[index].title.capitalized, value: Double(ages[index].count), color: tones[index])
                }, label: "By day captured", showsLegend: false)
            }
            // With Differentiate Without Color the composition bar shows its
            // own legend, with each part's shape.
            if !differentiates || contrast == .increased {
                OLFlowLayout(spacing: 14, lineSpacing: 6) {
                    ForEach(Array(shown.enumerated()), id: \.element) { place, index in
                        HStack(spacing: 5) {
                            Image(systemName: differentiates ? OLCompositionBar.shapes[place % OLCompositionBar.shapes.count]
                                  : "circle.fill")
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

/// An age's colour in the Inbox's bar: ink at a strength over the page,
/// today's faintest and earlier's full, and the count's colour on it, which
/// only Increase Contrast prints: ink on the faint part, the page on the
/// two stronger. The strengths are about 2:1 apart in lightness, so the
/// parts tell apart without hue, and each count holds 4.5:1 on its part
/// in light and dark (today 0.3: ink on about 0xBBBBBB; yesterday 0.65:
/// the page on about 0x6B6B6B in light, 0xA2A2A2 in dark).
private struct InboxAgeTone {
    let fill: Color
    let count: Color

    /// Today, yesterday, earlier.
    static let all = [
        InboxAgeTone(fill: OL.ink.opacity(0.3), count: OL.ink),
        InboxAgeTone(fill: OL.ink.opacity(0.65), count: OL.ground),
        InboxAgeTone(fill: OL.ink, count: OL.ground),
    ]
}

/// The age bar with Increase Contrast: each part as wide as its share,
/// never narrower than its count, 2 pt of page between parts, and the
/// count printed inside where it fits. With Differentiate Without Color
/// each part also wears its legend's shape. Hidden from VoiceOver: the
/// summary says the counts.
private struct InboxAgeBar: View {
    let parts: [(count: Int, tone: InboxAgeTone)]
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiates

    var body: some View {
        InboxAgeBarLayout(values: parts.map { Double($0.count) }) {
            ForEach(Array(parts.enumerated()), id: \.offset) { place, part in
                // The count where there's room for it, else the colour alone.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 3) {
                        if differentiates {
                            Image(systemName: OLCompositionBar.shapes[place % OLCompositionBar.shapes.count])
                                .font(.system(size: 8, weight: .bold))
                        }
                        Text(part.count.formatted()).monospacedDigit()
                    }
                    .font(OLFont.meta.weight(.semibold))
                    .padding(.horizontal, 8)
                    Color.clear.frame(width: 4)
                }
                .foregroundStyle(part.tone.count)
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(part.tone.fill)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }
}

/// Parts side by side, 2 pt apart, each as wide as its share of the line
/// but never narrower than it would be at its ideal (its count's width):
/// those that would be take that, and the rest share what's left by value.
/// As tall as the tallest part.
private struct InboxAgeBarLayout: Layout {
    let values: [Double]
    var spacing: CGFloat = 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = proposal.width ?? ideal.map(\.width).reduce(0, +) + gaps(subviews)
        return CGSize(width: width, height: ideal.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (index, width) in widths(bounds.width - gaps(subviews), subviews: subviews).enumerated() {
            subviews[index].place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }

    private func gaps(_ subviews: Subviews) -> CGFloat { CGFloat(max(0, subviews.count - 1)) * spacing }

    /// Shares of `room` by value, lifting any part under its ideal width to
    /// it and sharing what's left among the others; by value alone when
    /// the ideals don't all fit.
    private func widths(_ room: CGFloat, subviews: Subviews) -> [CGFloat] {
        let count = min(values.count, subviews.count)
        let minimums = subviews.prefix(count).map { $0.sizeThatFits(.unspecified).width }
        var fixed = [CGFloat?](repeating: nil, count: count)
        if minimums.reduce(0, +) <= room {
            while true {
                let free = (0..<count).filter { fixed[$0] == nil }
                let left = room - fixed.compactMap(\.self).reduce(0, +)
                let total = free.map { values[$0] }.reduce(0, +)
                guard let under = free.first(where: { total > 0 && left * values[$0] / total < minimums[$0] }) else { break }
                fixed[under] = minimums[under]
            }
        }
        let free = (0..<count).filter { fixed[$0] == nil }
        let left = max(0, room - fixed.compactMap(\.self).reduce(0, +))
        let total = max(free.map { values[$0] }.reduce(0, +), .leastNonzeroMagnitude)
        return (0..<count).map { fixed[$0] ?? left * values[$0] / total }
    }
}

private struct InboxRow: View {
    let task: Block
    let depth: Int
    let now: Date
    /// Lit as the one whose card is beside the rows.
    var isPicked = false
    /// Beside the card, a tap picks the row rather than opening it.
    var pick: ((Block) -> Void)?
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let closing = env.actions.isClosing(task.id)
        let details = metadata(closing: closing)
        OLTaskChipRow(title: task.displayTitle,
                      state: PhoneTaskRow.check(for: task, closing: closing, now: now, calendar: env.settings.calendar),
                      priority: task.isCompleted ? .none : task.priority,
                      starred: task.isStarred && !task.isCompleted,
                      depth: depth, subtitle: details.subtitle, trailing: details.trailing,
                      onToggle: { env.actions.toggle(task) },
                      onOpen: { if let pick, !task.isCompleted { pick(task) } else { env.navigator.open(.taskDetail(task.id)) } },
                      openHint: pick != nil && !task.isCompleted ? "Shows its triage card" : "Opens the task",
                      dueControl: PhoneTaskRow.dueMenu(for: task, trailing: details.trailing, closing: closing, style: .chip),
                      isOpen: isPicked)
            .background(isPicked ? OL.selectionWash : .clear)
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
            return (nil, .due(PhoneTaskRow.withTime(due, of: task, now: now, calendar: calendar),
                              hasTime: task.includesTime && due.tone != .late))
        }
        return (depth == 0 ? Self.source(of: task, now: now, calendar: calendar) : nil, nil)
    }

    /// Where and when a capture came in, "Share sheet · 2 h ago". Until
    /// tasks keep their source (PLAN.md, "Source"), when alone.
    static func source(of task: Block, now: Date, calendar: Calendar) -> String {
        let minutes = Int(now.timeIntervalSince(task.createdAt) / 60)
        let days = CompactText.dayOffset(from: now, to: task.createdAt, calendar: calendar)
        let when = switch (minutes, days) {
        case (..<1, _): "Just now"
        case (..<60, 0): "\(minutes) min ago"
        case (_, 0): "\(minutes / 60) h ago"
        case (_, -1): "Yesterday"
        case (_, -6 ... -2): CompactText.weekday(task.createdAt, calendar: calendar)
        default: CompactText.day(task.createdAt, now: now, calendar: calendar)
        }
        return when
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
        .buttonStyle(OLPressStyle(scale: 0.98))
        .accessibilityHint("Files them one by one")
        .accessibilityIdentifier("inbox.triage")
    }
}
