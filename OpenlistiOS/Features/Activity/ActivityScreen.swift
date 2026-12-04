//
//  ActivityScreen.swift
//  OpenlistiOS
//

import SwiftData
import SwiftUI

/// Activity, pushed from Today or Settings, as a dashboard
/// (docs/design/ios-taste/A.md; Health's metric template): the twelve weeks'
/// count as the hero with the streak beside it, the weeks as the Mac's
/// heatmap, whose days also pick a day, what was done on the picked day, and
/// Recent changes, the newest with Undo while this session can take it back.
struct ActivityScreen: View {
    @Environment(PhoneEnvironment.self) private var env
    @State private var heatmap: ActivityHeatmap?
    @State private var heatmapCache = ActivityHeatmapCache()
    /// The saved history couldn't be read: the page says so, with Try
    /// Again, rather than look as if nothing was done.
    @State private var unreadable = false
    @State private var changes: [ActivityChange] = []
    /// The picked day; nil for today.
    @State private var day: Date?
    /// Recent changes' card is wide enough for each change's time to sit
    /// at its trailing edge, as the day's done rows set theirs.
    @State private var wideChanges = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let navigator = env.navigator
        let now = env.now
        let calendar = env.settings.calendar
        let today = calendar.startOfDay(for: now)
        let selected = day ?? today
        OLScreen(identifier: PhoneRoute.activity.screenIdentifier, mode: .dashboard) {
            OLTopBar { OLBackButton(env.backTitle(for: .activity)) { navigator.pop() } }
        } content: {
            OLHeader("Activity")
            if let heatmap {
                hero(heatmap, today: today, selected: selected, calendar: calendar)
                    .padding(.top, OLMetrics.headerGap)
                dayGroup(heatmap: heatmap, day: selected, today: today, now: now)
            } else if unreadable {
                OLLoadFailure("Couldn’t read saved activity.", retry: reload)
                    .padding(.top, 40)
                    .accessibilityIdentifier("activity.unreadable")
            }
            if !changes.isEmpty {
                OLGroup("Recent changes") {
                    let trailingTimes = wideChanges && !typeSize.isAccessibilitySize
                    VStack(spacing: 0) {
                        ForEach(Array(changes.enumerated()), id: \.element.id) { index, change in
                            changeRow(change, undoable: index == 0 && canUndo(change), now: now, trailingTime: trailingTimes)
                                .overlay(alignment: .top) { OLSeparatorLine(separator: index == 0 ? .none : .plain) }
                        }
                    }
                    .onGeometryChange(for: Bool.self) { $0.size.width >= Self.trailingTimeWidth } action: { wideChanges = $0 }
                    .olCard()
                }
            }
        }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in reload() }
        .onChange(of: env.remoteChangeCount) { reload() }
    }

    private func summary(_ heatmap: ActivityHeatmap) -> String {
        let total = "\(heatmap.total) done in 12 weeks"
        return heatmap.streak > 0 ? "\(heatmap.streak)-day streak · \(total)" : total
    }

    /// The hero card: the twelve weeks' count at display size with the
    /// streak a step smaller beside it, both in ink as every dashboard's
    /// figures are, and the weeks as the Mac's heatmap, whose days pick the
    /// day below. Where the card is wide (an iPad), the figures stand to the
    /// left of the grid at the Mac's size; narrower, over it, the grid
    /// sharing the card's width out. VoiceOver reads the figures as one
    /// line, the summary.
    private func hero(_ heatmap: ActivityHeatmap, today: Date, selected: Date, calendar: Calendar) -> some View {
        let pick: (Date) -> Void = { day = $0 == today ? nil : $0 }
        return OLCard(spacing: 18) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 18) {
                        totalMetric(heatmap)
                        if heatmap.streak > 0 { streakMetric(heatmap, alignment: .leading) }
                    }
                    .fixedSize()
                    .modifier(SummaryElement(label: summary(heatmap)))
                    Spacer(minLength: 0)
                    OLActivityHeatmap(heatmap: heatmap, selection: selected, today: today,
                                      cell: OLActivityHeatmap.maxCell, pick: pick)
                }
                VStack(alignment: .leading, spacing: 18) {
                    figures(heatmap)
                    OLActivityHeatmap(heatmap: heatmap, selection: selected, today: today, pick: pick)
                }
            }
            if heatmap.total == 0 {
                Text("Nothing done yet. Each task you complete shades its day.")
                    .font(OLFont.note)
                    .foregroundStyle(OL.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func totalMetric(_ heatmap: ActivityHeatmap) -> OLHeroMetric {
        OLHeroMetric(heatmap.total, unit: "done", label: "in 12 weeks")
    }

    private func streakMetric(_ heatmap: ActivityHeatmap, alignment: HorizontalAlignment) -> OLHeroMetric {
        OLHeroMetric(heatmap.streak, unit: heatmap.streak == 1 ? "day" : "days", label: "Streak", scale: .stat,
                     alignment: alignment)
    }

    private func figures(_ heatmap: ActivityHeatmap) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .lastTextBaseline, spacing: 16) {
                totalMetric(heatmap)
                Spacer(minLength: 0)
                if heatmap.streak > 0 { streakMetric(heatmap, alignment: .trailing) }
            }
            VStack(alignment: .leading, spacing: 12) {
                totalMetric(heatmap)
                if heatmap.streak > 0 { streakMetric(heatmap, alignment: .leading) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .modifier(SummaryElement(label: summary(heatmap)))
    }

    // MARK: The picked day

    private func dayGroup(heatmap: ActivityHeatmap, day: Date, today: Date, now: Date) -> some View {
        let calendar = env.settings.calendar
        let entry = heatmap.days.first { calendar.isDate($0.id, inSameDayAs: day) }
        let done = (entry?.completions ?? []).sorted { $0.date > $1.date }
        let title = day == today ? "Today" : OLFormat.eyebrowDate(day, calendar: calendar)
        let count = entry?.count ?? 0
        return OLGroup(title) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(count)")
                    .font(OLFont.statSmall)
                    .foregroundStyle(OL.ink)
                    .contentTransition(.numericText(value: Double(count)))
                Text("done").font(OLFont.unit)
            }
            .accessibilityElement(children: .combine)
        } content: {
            if done.isEmpty {
                Text(day == today ? "Nothing done yet today." : "Nothing done this day.")
                    .font(OLFont.note)
                    .foregroundStyle(OL.muted)
                    .padding(.horizontal, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(done.enumerated()), id: \.element.id) { index, item in
                        doneRow(item, separator: index == 0 ? .none : .task(nested: false))
                    }
                }
                .olCard()
            }
        }
        .accessibilityIdentifier("activity.day")
    }

    private func doneRow(_ item: ActivityCompletion, separator: OLSeparator) -> some View {
        let task = item.taskID.flatMap { env.store.block(id: $0) }
        return Button {
            if let task { env.navigator.open(.taskDetail(task.id)) }
        } label: {
            HStack(spacing: 14) {
                OLCheckmark(state: .done)
                Text(item.title.isEmpty ? "Untitled" : item.title)
                    .font(OLFont.rowTitle)
                    .foregroundStyle(OL.ink)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(CompactText.clock(item.date, calendar: env.settings.calendar))
                    .font(OLFont.trailing)
                    .foregroundStyle(OL.muted)
            }
            .padding(.vertical, 13)
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .overlay(alignment: .top) { OLSeparatorLine(separator: separator) }
            .contentShape(.rect)
        }
        .buttonStyle(OLRowPressStyle())
        .disabled(task == nil)
        .accessibilityElement(children: .combine)
    }

    // MARK: Recent changes

    /// From this wide, a change's time goes to the row's trailing edge: an
    /// iPad's column, where under the words it would sit a long way from
    /// the Undo it belongs with.
    private nonisolated static let trailingTimeWidth: CGFloat = 520

    private func changeRow(_ change: ActivityChange, undoable: Bool, now: Date, trailingTime: Bool) -> some View {
        let ago = ActivityChange.ago(change.date, now: now)
        return HStack(spacing: 12) {
            Group {
                if trailingTime {
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(change.text)
                            .font(OLFont.note)
                            .foregroundStyle(OL.ink)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(ago)
                            .font(OLFont.trailing)
                            .foregroundStyle(OL.muted)
                            .fixedSize()
                    }
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(change.text)
                            .font(OLFont.note)
                            .foregroundStyle(OL.ink)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        Text(ago)
                            .font(OLFont.meta)
                            .foregroundStyle(OL.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .accessibilityElement(children: .combine)
            if undoable {
                OLChipButton(OLChip("Undo", small: true, tint: OL.accentText)) { env.actions.undoLatest() }
                    .accessibilityLabel("Undo \(change.text)")
                    .accessibilityIdentifier("activity.undo")
            }
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 16)
        .frame(minHeight: 62)
    }

    /// The newest row is this session's latest step, which it can still undo:
    /// a saved change from the moment of that step, or up to its completion
    /// dwell after, or the work session a start made; never another device's
    /// change since.
    private func canUndo(_ change: ActivityChange) -> Bool {
        guard let latest = env.actions.latest else { return false }
        // Work started: the row of the session that start made, while the
        // start can still be taken back whole.
        guard change.isSaved else {
            return Date.now.timeIntervalSince(latest.at) <= PhoneActions.startUndoWindow
                && latest.sessionID.map { $0.uuidString == change.id } ?? false
        }
        let delay = change.date.timeIntervalSince(latest.at)
        return delay >= -2 && delay <= env.actions.dwell + 5
    }

    private func reload() {
        let now = env.now
        // Saves that leave the completion history alone keep the heatmap.
        do {
            if try heatmapCache.refresh(store: env.store, now: now, calendar: env.settings.calendar) { heatmap = heatmapCache.heatmap }
            unreadable = false
        } catch {
            heatmapCache = ActivityHeatmapCache()
            heatmap = nil
            unreadable = true
        }
        changes = ActivityChange.recent(in: env.store, now: now)
    }
}

/// The hero's figures as one VoiceOver line: "6-day streak · 81 done in 12
/// weeks".
private struct SummaryElement: ViewModifier {
    let label: String

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier("activity.summary")
    }
}

/// One row of Recent changes: what happened, in a sentence, and when.
struct ActivityChange: Identifiable, Equatable {
    let id: String
    let text: String
    let date: Date
    /// A saved change, rather than work started, which no step undoes.
    var isSaved = true

    /// The newest saved changes, a step's events as one row, with work
    /// started and resumed, which no saved event records.
    @MainActor
    static func recent(in store: Store, now: Date, limit: Int = 8) -> [ActivityChange] {
        var rows: [ActivityChange] = []
        var batches: Set<UUID> = []
        for event in store.recentActivity(limit: 60) {
            if let batch = event.batchID {
                guard batches.insert(batch).inserted else { continue }
            }
            rows.append(ActivityChange(id: event.id.uuidString, text: sentence(for: event), date: event.timestamp))
        }
        let sessions = store.workSessions().sorted { $0.startedAt < $1.startedAt }
        var seen: Set<UUID> = []
        for session in sessions where session.startedAt <= now {
            let resumed = !seen.insert(session.occurrenceID).inserted
            rows.append(ActivityChange(id: session.id.uuidString,
                                       text: "\(resumed ? "Resumed" : "Started") \(session.title)", date: session.startedAt,
                                       isSaved: false))
        }
        return Array(rows.sorted { $0.date > $1.date }.prefix(limit))
    }

    static func sentence(for event: ActivityEvent) -> String {
        let title = event.title.isEmpty ? "Untitled" : event.title
        switch event.kind {
        case .created: return event.change?.copy == nil ? "Added \(title)" : "Duplicated \(title)"
        case .completed: return "Completed \(title)"
        case .reopened: return "Reopened \(title)"
        case .scheduled: return "Scheduled \(title)"
        case .unscheduled: return "Cleared the date of \(title)"
        case .moved:
            if let list = event.change?.after?.listTitle { return "Moved \(title) to \(list)" }
            return "Moved \(title)"
        case .deleted: return "Trashed \(title)"
        case .labeled: return "Labelled \(title)"
        case .starred: return "Starred \(title)"
        case .listCreated: return "Created the list \(title)"
        case .listDeleted: return "Trashed the list \(title)"
        case .noteAdded: return "Added a note to \(title)"
        case .renamed: return "Renamed \(title)"
        case .completionUndone: return "Undid completing \(title)"
        case .restored: return "Restored \(title)"
        }
    }

    /// "just now", "40 min ago", "3 hours ago", "yesterday", "4 days ago".
    static func ago(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<60: return "just now"
        case ..<3600: return "\(Int(seconds / 60)) min ago"
        default: return CompactText.ago(date, now: now)
        }
    }
}
