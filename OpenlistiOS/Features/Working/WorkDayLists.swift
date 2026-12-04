//
//  WorkDayLists.swift
//  OpenlistiOS
//

import SwiftUI

/// The Work tab's day after its two cards, as the Mac's Work page lists it:
/// the rest of today's planned work, each slot with a play that starts it,
/// then today's sessions, each its span and minutes. Work is the
/// day's work done and to do; the hours themselves are Today's.
struct WorkDayLists: View {
    let now: Date
    /// What's in hand, which the card above shows and the queue leaves out.
    let inHand: UUID?
    /// Above the first group: a group's gap under the cards, none where it
    /// heads a column of its own (a wide iPad's).
    var leadSpacing: CGFloat = OLMetrics.groupGap
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let planned = Self.planned(env.calendar.visibleBlocks, now: now, inHand: inHand, calendar: env.settings.calendar)
        let sessions = Self.sessions(env.store.workSessions(), now: now, calendar: env.settings.calendar)
        VStack(alignment: .leading, spacing: 0) {
            OLGroup("Planned today", topSpacing: leadSpacing) {
                if planned.isEmpty {
                    WorkQueueEmpty(inHand: inHand != nil)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(planned.enumerated()), id: \.element.id) { index, block in
                            WorkPlannedRow(block: block, separator: index == 0 ? .none : .inset(48))
                        }
                    }
                    .olCard()
                }
            }
            if !sessions.isEmpty {
                // "Sessions", as the Mac's Work page names them: the card
                // above says how long was worked today.
                OLGroup("Sessions") {
                    VStack(spacing: 0) {
                        ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                            WorkSessionRow(session: session, now: now, separator: index == 0 ? .none : .inset(48))
                        }
                    }
                    .olCard()
                }
            }
        }
    }

    /// The rest of today's planned work in order, not done, not over, and
    /// not the work in hand.
    static func planned(_ blocks: [PlannedBlock], now: Date, inHand: UUID?, calendar: Calendar) -> [PlannedBlock] {
        blocks.filter { block in
            !block.isCompleted && !block.isActive && block.end > now && block.taskID != inHand
                && calendar.isDate(block.start, inSameDayAs: now)
        }
        .sorted { $0.start < $1.start }
    }

    /// Today's sessions, the earliest first.
    static func sessions(_ all: [WorkSession], now: Date, calendar: Calendar) -> [WorkSession] {
        all.filter { calendar.isDate($0.startedAt, inSameDayAs: now) && $0.startedAt <= now }
            .sorted { $0.startedAt < $1.startedAt }
    }
}

/// A row of the Work tab's lists, as a task row is drawn: the list's
/// glyph, the title, its times under it, and a figure at its end (on the
/// times' line at the accessibility sizes). The row opens its task; an
/// accessory (a play) is a target of its own beside it.
private struct WorkRow<Accessory: View>: View {
    let icon: String?
    let accent: Color
    let title: String
    /// "11:30–11:50", "10:00–now".
    let times: String
    /// The minutes a session holds, at the row's end.
    var figure: String?
    var figureTint: Color = OL.ink
    /// What VoiceOver reads after the title: the times and minutes.
    let spoken: String
    let identifier: String
    var separator: OLSeparator = .none
    /// Opens the task; nil once there's no task to open.
    let open: (() -> Void)?
    @ViewBuilder var accessory: Accessory
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        HStack(spacing: 8) {
            Button { open?() } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    OLListGlyph(icon: icon ?? "", accent: accent, size: 18)
                        .frame(width: 20)
                        .opacity(icon == nil ? 0 : 1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(OLFont.rowTitle)
                            .foregroundStyle(OL.ink)
                            .lineLimit(large ? nil : 2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            Text(times)
                            if large, let figure { Text(figure).fontWeight(.semibold).foregroundStyle(figureTint) }
                        }
                        .font(OLFont.trailing)
                        .foregroundStyle(OL.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !large, let figure {
                        Text(figure)
                            .font(OLFont.trailing.weight(.semibold))
                            .foregroundStyle(figureTint)
                            .fixedSize()
                    }
                }
                .padding(.vertical, 10)
                .frame(minHeight: OLMetrics.rowHeight)
                .contentShape(.rect)
            }
            .buttonStyle(OLRowPressStyle())
            .disabled(open == nil)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(spoken)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(open == nil ? "" : "Opens the task")
            .accessibilityIdentifier(identifier)
            accessory
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .overlay(alignment: .top) { OLSeparatorLine(separator: separator) }
    }
}

/// A planned slot: opens its task; its play starts the work and opens
/// Working, as the Now card's does.
private struct WorkPlannedRow: View {
    let block: PlannedBlock
    let separator: OLSeparator
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        let task = env.store.block(id: block.taskID)
        let list = library.list(task?.listID)
        let title = task?.displayTitle ?? block.titleSnapshot ?? "Task"
        let calendar = env.settings.calendar
        let start = CompactText.clock(block.start, calendar: calendar)
        let end = CompactText.clock(block.end, calendar: calendar)
        let navigator = env.navigator
        WorkRow(icon: list?.icon, accent: list.map { OLAccentTone.readable($0.accent) } ?? OL.muted, title: title,
                times: "\(start)–\(end)", spoken: "Planned \(start) to \(end)", identifier: "work.planned",
                separator: separator, open: task == nil ? nil : { navigator.open(.taskDetail(block.taskID)) }) {
            // A well, not the accent: Working's own button is the page's one
            // filled action.
            OLIconButton("play.fill", label: "Start working on \(title)", kind: .plain, iconSize: 15,
                         tint: OL.accentText) {
                guard let task else { return }
                if env.actions.startWork(task) { navigator.open(.working) }
            }
            .disabled(task == nil)
            .accessibilityIdentifier("work.planned.start")
        }
        .contextMenu { if let task { PhoneTaskMenu(task: task) } }
    }
}

/// A recorded session: its task, the span it ran ("10:00–now" while it
/// runs) and the minutes it holds. Opens its task while there is one.
private struct WorkSessionRow: View {
    let session: WorkSession
    let now: Date
    let separator: OLSeparator
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library

    var body: some View {
        let list = library.list(session.listID)
        let calendar = env.settings.calendar
        let minutes = Int(env.calendar.recordedMinutes(for: session, now: now).rounded(.down))
        let start = CompactText.clock(session.startedAt, calendar: calendar)
        let end = session.endedAt.map { CompactText.clock($0, calendar: calendar) }
        let title = session.title.isEmpty ? "Task" : session.title
        let navigator = env.navigator
        let taskID = session.taskID
        WorkRow(icon: list?.icon, accent: list.map { OLAccentTone.readable($0.accent) } ?? OL.muted, title: title,
                times: "\(start)–\(end ?? "now")", figure: OLFormat.span(minutes),
                figureTint: end == nil ? OL.accentText : OL.ink,
                spoken: "\(OLEstimateSlider.spoken(max(1, minutes))), from \(start)\(end.map { " to \($0)" } ?? ", still running")",
                identifier: "work.session", separator: separator,
                open: env.store.block(id: taskID) == nil ? nil : { navigator.open(.taskDetail(taskID)) }) {
            EmptyView()
        }
    }
}

/// Nothing more planned today: says so, and where the day's plan is made.
private struct WorkQueueEmpty: View {
    let inHand: Bool
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        OLNowNote(inHand ? "Nothing else planned today" : "Nothing planned for the rest of today",
                  actionTitle: "Plan", identifier: "work.plan") {
            env.navigator.openTimeline(on: nil)
        }
        .accessibilityHint("Opens today’s timeline, where tasks get a time")
        .padding(.horizontal, 18)
        .padding(.vertical, 4)
        .olCard()
    }
}
