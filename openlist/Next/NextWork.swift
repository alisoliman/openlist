//
//  NextWork.swift
//  openlist
//

import SwiftData
import SwiftUI

// MARK: - Work

/// The work in hand as a page, the iPhone's and iPad's Work tab on the Mac:
/// what's recorded today as a figure over the day's hours, the task on now
/// (or next) with its timer and controls, and today's sessions, beside the
/// day's schedule as Today lays it out. The Work panel the notch opens shows
/// the same task; this is its home in the sidebar.
struct NextWorkScreen: View {
    @Environment(AppEnvironment.self) private var env
    @State private var choosingTask = false
    @State private var movingBlock: PlannedBlock?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
            let now = context.date
            let sessions = Self.sessions(env.store.workSessions(), on: now)
            let minutes = sessions.reduce(0) { $0 + env.calendar.recordedMinutes(for: $1, now: now) }
            let planned = Self.planned(env.calendar.visibleBlocks, now: now, working: env.calendar.selectedWorkTask?.id)
            NXTodayLayout(rowIDs: [], now: now, toPlan: []) {
                NXScreenHeader(tile: .icon("timer"), place: .amber, title: "Work",
                               subtitle: now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            } tasks: {
                VStack(alignment: .leading, spacing: 16) {
                    NXWorkRecorded(sessions: sessions, minutes: Int(minutes.rounded()), now: now)
                        .modifier(NXWorkCard())
                    VStack(alignment: .leading, spacing: 0) {
                        if choosingTask || movingBlock != nil {
                            Text(WorkPanelContent.title(choosingTask: choosingTask, moving: movingBlock != nil))
                                .font(.system(size: NXType.body, weight: .semibold))
                                .foregroundStyle(NX.ink)
                                .padding(.bottom, 12)
                        }
                        WorkPanelContent(choosingTask: $choosingTask, movingBlock: $movingBlock)
                    }
                    .modifier(NXWorkCard())
                    if !planned.isEmpty { NXWorkPlanned(blocks: planned).padding(.top, 8) }
                    if !sessions.isEmpty { NXWorkSessions(sessions: sessions, now: now).padding(.top, 8) }
                }
                .padding(.top, 22)
            }
        }
        .onAppear { if env.calendar.workSelection == nil { env.calendar.selectCurrentWork() } }
    }

    /// Today's recorded work, the earliest first.
    static func sessions(_ all: [WorkSession], on now: Date) -> [WorkSession] {
        all.filter { Calendar.current.isDate($0.startedAt, inSameDayAs: now) }.sorted { $0.startedAt < $1.startedAt }
    }

    /// The rest of today's planned work, in order, without the task in hand.
    static func planned(_ blocks: [PlannedBlock], now: Date, working: UUID?) -> [PlannedBlock] {
        blocks.filter { block in
            !block.isCompleted && !block.isActive && block.end > now && block.taskID != working
                && Calendar.current.isDate(block.start, inSameDayAs: now)
        }
        .sorted { $0.start < $1.start }
    }
}

/// A Work page card: the phone's dashboard card, `NX.card` on the paper.
private struct NXWorkCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NX.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .nxCardShadow(radius: 14, hairline: 0.08, drop: 0.05, y: 6, blur: 18)
    }
}

/// What's recorded today, as the phone's Worked today card: its label in
/// Work's colour, the minutes as a figure in SF Rounded, and the day's hours
/// with the work on them.
private struct NXWorkRecorded: View {
    @Environment(\.nextStyle) private var style
    let sessions: [WorkSession]
    let minutes: Int
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label("Recorded today", systemImage: "timer")
                    .labelStyle(NXTightLabel())
                    .font(.system(size: NXType.caption, weight: .semibold))
                    .kerning(0.6)
                    .textCase(.uppercase)
                    .foregroundStyle(NXPlaceColor.amber.text)
                Spacer(minLength: 8)
                Text(latest)
                    .font(.system(size: NXType.callout, weight: .medium))
                    .foregroundStyle(NX.textTertiary)
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(minutes >= 60 ? NXFormat.minutes(minutes) : "\(minutes)")
                    .font(NX.rounded(NXType.hero))
                    .foregroundStyle(style.accentText)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if minutes < 60 {
                    Text("min")
                        .font(.system(size: NXType.caption, weight: .semibold))
                        .kerning(0.6)
                        .textCase(.uppercase)
                        .foregroundStyle(NX.textTertiary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(minutes) minutes recorded today")
            NXWorkDayStrip(sessions: sessions, now: now)
        }
    }

    /// The last session's task and when it began, or that nothing has been.
    private var latest: String {
        guard let last = sessions.last else { return "Nothing recorded yet" }
        let title = last.title.isEmpty ? "Task" : last.title
        return last.endedAt == nil ? "\(title) since \(NXFormat.clock(last.startedAt))"
                                   : "\(title) at \(NXFormat.clock(last.startedAt))"
    }
}

/// The rest of today's planned work, each with its start.
private struct NXWorkPlanned: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    let blocks: [PlannedBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NXCapsTitle(text: "Planned today").padding(.bottom, 8)
            ForEach(blocks, id: \.id) { block in
                let task = env.store.block(id: block.taskID)
                let title = task?.displayTitle ?? block.titleSnapshot ?? "Task"
                HStack(spacing: 10) {
                    if let list = library.list(task?.listID) {
                        NXListGlyph(list: list, size: 12).frame(width: 16).accessibilityHidden(true)
                    }
                    Text(title)
                        .font(.system(size: NXType.body, weight: .medium))
                        .foregroundStyle(NX.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(NXFormat.clock(block.start))–\(NXFormat.clock(block.end))")
                        .font(NX.mono(NXType.caption))
                        .foregroundStyle(NX.textTertiary)
                    Button { env.workbench.startWork(block.taskID) } label: {
                        Image(systemName: "play.fill").font(.system(size: NXType.micro)).frame(width: 12, height: 12)
                    }
                    .buttonStyle(NXHoverButtonStyle(hover: style.accentHover, rest: style.accent, radius: 12,
                                                    padding: EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6),
                                                    foreground: style.onAccent, hoverForeground: style.onAccent))
                    .help("Start Working")
                    .accessibilityLabel("Start working on \(title)")
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
                .onTapGesture { env.workbench.inspect(block.taskID) }
                .accessibilityElement(children: .contain)
            }
        }
    }
}

/// The day from 07:00 to 21:00 as a track, today's recorded work on it in
/// the honey and a tick at now, as the phone's Worked today strip.
private struct NXWorkDayStrip: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    let sessions: [WorkSession]
    let now: Date

    var body: some View {
        let day = Calendar.current.startOfDay(for: now)
        let start = day.addingTimeInterval(7 * 3600), end = day.addingTimeInterval(21 * 3600)
        let span = end.timeIntervalSince(start)
        func x(_ date: Date, _ width: CGFloat) -> CGFloat {
            CGFloat(min(1, max(0, date.timeIntervalSince(start) / span))) * width
        }
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(NX.track)
                    ForEach(sessions, id: \.id) { session in
                        let from = x(session.startedAt, width)
                        let to = x(session.endedAt ?? now, width)
                        Capsule().fill(style.accentMark)
                            .frame(width: max(6, to - from))
                            .offset(x: from)
                    }
                    if now > start && now < end {
                        RoundedRectangle(cornerRadius: 1).fill(NX.ink)
                            .frame(width: 2, height: 14)
                            .offset(x: x(now, width) - 1)
                    }
                }
                .frame(height: 8)
                .frame(maxHeight: .infinity)
            }
            .frame(height: 14)
            HStack {
                Text(NXFormat.clock(start))
                Spacer()
                Text(NXFormat.clock(end))
            }
            .font(NX.mono(NXType.micro))
            .foregroundStyle(NX.textTertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sessions.isEmpty ? "Nothing recorded today"
                                             : "\(sessions.count) \(sessions.count == 1 ? "session" : "sessions") recorded today")
    }
}

/// Today's sessions, newest last, each its task, list and span.
private struct NXWorkSessions: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let sessions: [WorkSession]
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NXCapsTitle(text: "Recorded today").padding(.bottom, 8)
            ForEach(sessions, id: \.id) { session in
                HStack(spacing: 10) {
                    if let list = library.list(session.listID) {
                        NXListGlyph(list: list, size: 12).frame(width: 16).accessibilityHidden(true)
                    }
                    Text(session.title.isEmpty ? "Task" : session.title)
                        .font(.system(size: NXType.body, weight: .medium))
                        .foregroundStyle(NX.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(NXFormat.clock(session.startedAt))–\(session.endedAt.map(NXFormat.clock) ?? "now")")
                        .font(NX.mono(NXType.caption))
                        .foregroundStyle(NX.textTertiary)
                    Text(NXFormat.minutes(Int(env.calendar.recordedMinutes(for: session, now: now).rounded())))
                        .font(.system(size: NXType.caption, weight: .semibold))
                        .foregroundStyle(NX.textSecondary)
                        .monospacedDigit()
                        .frame(minWidth: 44, alignment: .trailing)
                }
                .padding(.vertical, 7)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
