//
//  NextWork.swift
//  openlist
//

import SwiftData
import SwiftUI

// MARK: - Work

/// The work in hand as a page, the iPhone's and iPad's Work tab on the Mac:
/// one card, the task on now (or next) with its timer and controls on top
/// and what's worked today in its footer, a total over the day's hours,
/// beside the queue still planned for today and the sessions recorded.
/// Today already shows the day's schedule, so Work doesn't repeat it, and
/// the toolbar's notch stands down while this page shows the same clock.
/// The Work panel the notch opens shows the same task; this is its home in
/// the sidebar.
struct NextWorkScreen: View {
    @Environment(AppEnvironment.self) private var env
    @State private var choosingTask = false
    @State private var movingBlock: PlannedBlock?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
            let now = context.now
            let sessions = Self.sessions(env.store.workSessions(), on: now)
            let minutes = sessions.reduce(0) { $0 + env.calendar.recordedMinutes(for: $1, now: now) }
            let planned = Self.planned(env.calendar.visibleBlocks, now: now, working: env.calendar.selectedWorkTask?.id)
            NXPage {
                NXScreenHeader(tile: .icon("timer"), place: .amber, title: "Work",
                               subtitle: now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                NXWorkColumns {
                    // One hero: the work in hand leads, the day's total is its footer.
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            if choosingTask || movingBlock != nil {
                                Text(WorkPanelContent.title(choosingTask: choosingTask, moving: movingBlock != nil))
                                    .font(.system(size: NXType.body, weight: .semibold))
                                    .foregroundStyle(NX.ink)
                                    .padding(.bottom, 12)
                            }
                            WorkPanelContent(choosingTask: $choosingTask, movingBlock: $movingBlock)
                        }
                        .padding(20)
                        NXWorkToday(sessions: sessions, minutes: Int(minutes.rounded()), now: now)
                            .padding(.horizontal, 20)
                            .padding(.top, 14)
                            .padding(.bottom, 16)
                            .background(NX.ink(0.02))
                            .overlay(alignment: .top) { NXHairline(NX.ink(0.08)) }
                    }
                    .modifier(NXWorkCard())
                    VStack(alignment: .leading, spacing: 28) {
                        NXWorkPlanned(blocks: planned, now: now)
                        if !sessions.isEmpty { NXWorkSessions(sessions: sessions, now: now) }
                    }
                    // In line with the card's first words, inside its 20pt padding.
                    .padding(.top, 20)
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

/// The Work page's card: the phone's dashboard card, `NX.card` on the
/// paper, its footer band clipped to its corners.
private struct NXWorkCard: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NX.card, in: shape)
            .clipShape(shape)
            .nxCardShadow(radius: 14, hairline: 0.08, drop: 0.05, y: 6, blur: 18)
    }
}

/// The card's footer, the phone's Worked today: its label in Work's colour
/// with the day's total and sessions beside it, over the day drawn as a
/// strip with the work on it. The timer above is the figure; the total
/// stays a line, so the same minutes aren't the page's subject twice.
private struct NXWorkToday: View {
    let sessions: [WorkSession]
    let minutes: Int
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label("Worked today", systemImage: "timer")
                    .labelStyle(NXTightLabel())
                    .font(.system(size: NXType.caption, weight: .semibold))
                    .kerning(0.6)
                    .textCase(.uppercase)
                    .foregroundStyle(NXPlaceColor.amber.text)
                Spacer(minLength: 8)
                Text(summary)
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .foregroundStyle(minutes > 0 ? NX.textSecondary : NX.textTertiary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Worked today")
            .accessibilityValue(minutes > 0 ? "\(minutes) minutes, \(sessionCount)" : "Nothing recorded yet")
            NXWorkDayStrip(sessions: sessions, now: now)
        }
    }

    private var sessionCount: String { sessions.count == 1 ? "1 session" : "\(sessions.count) sessions" }

    /// "40 min · 1 session", "1h 25m · 3 sessions", or that nothing has been.
    private var summary: String {
        guard minutes > 0 || !sessions.isEmpty else { return "Nothing recorded yet" }
        return "\(minutes < 60 ? "\(minutes) min" : NXFormat.minutes(minutes)) · \(sessionCount)"
    }
}

/// The rest of today's planned work, each with its slot and how soon, and
/// a Start; or that nothing else is planned.
private struct NXWorkPlanned: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    let blocks: [PlannedBlock]
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NXCapsTitle(text: "Planned today").padding(.bottom, 8)
            if blocks.isEmpty {
                Text("Nothing else planned today")
                    .font(.system(size: NXType.callout))
                    .foregroundStyle(NX.textTertiary)
                    .padding(.vertical, 6)
            }
            ForEach(blocks, id: \.id) { block in
                let task = env.store.block(id: block.taskID)
                let title = task?.displayTitle ?? block.titleSnapshot ?? "Task"
                HStack(alignment: .top, spacing: 10) {
                    NXWorkRowGlyph(list: library.list(task?.listID))
                    NXWorkRowText(title: title, detail: detail(block))
                    Button { env.workbench.startWork(block.taskID) } label: {
                        Image(systemName: "play.fill").font(.system(size: NXType.micro)).frame(width: 12, height: 12)
                    }
                    .buttonStyle(NXHoverButtonStyle(hover: style.accentHover, rest: style.accent, radius: 12,
                                                    padding: EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6),
                                                    foreground: style.onAccent, hoverForeground: style.onAccent))
                    .help("Start Working")
                    .accessibilityLabel("Start working on \(title)")
                }
                .padding(.vertical, 7)
                .contentShape(Rectangle())
                .onTapGesture { env.workbench.inspect(block.taskID) }
                .accessibilityElement(children: .contain)
            }
        }
    }

    /// "11:30–11:50 · in 50 min", or "now" once its slot has begun.
    private func detail(_ block: PlannedBlock) -> String {
        let span = "\(NXFormat.clock(block.start))–\(NXFormat.clock(block.end))"
        let minutes = Int(block.start.timeIntervalSince(now) / 60)
        if minutes <= 0 { return "\(span) · now" }
        return "\(span) · in \(minutes < 60 ? "\(minutes) min" : NXFormat.minutes(minutes))"
    }
}

/// A Work list row's list glyph, on the title's first line.
private struct NXWorkRowGlyph: View {
    let list: TaskList?

    var body: some View {
        Group {
            if let list { NXListGlyph(list: list, size: 12) } else { Color.clear }
        }
        .frame(width: 16, height: NX.lineHeight(NXType.body))
        .accessibilityHidden(true)
    }
}

/// A Work list row's title, up to two lines in the narrow column, over its
/// times.
private struct NXWorkRowText: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: NXType.body, weight: .medium))
                .foregroundStyle(NX.ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.system(size: NXType.caption, weight: .medium))
                .foregroundStyle(NX.textTertiary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The day as a track, today's recorded work on it in the accent and a
/// tick at now, as the phone's Worked today strip (`OLDayStrip`): from the
/// earlier of 07:00 and the first work's hour to the later of 21:00 and
/// the hour after the last work or now.
private struct NXWorkDayStrip: View {
    @Environment(\.nextStyle) private var style
    let sessions: [WorkSession]
    let now: Date
    private let track: CGFloat = 12

    var body: some View {
        let bounds = bounds
        let span = max(1, bounds.to.timeIntervalSince(bounds.from))
        func x(_ date: Date, _ width: CGFloat) -> CGFloat {
            CGFloat(min(1, max(0, date.timeIntervalSince(bounds.from) / span))) * width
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
                            .frame(width: max(track, to - from))
                            .offset(x: min(from, width - track))
                    }
                }
                .frame(height: track)
                .overlay(alignment: .leading) {
                    // Now: a tick standing past the track's edges.
                    if now > bounds.from && now < bounds.to {
                        Capsule().fill(NX.ink)
                            .frame(width: 2, height: track + 8)
                            .offset(x: min(max(0, x(now, width) - 1), width - 2))
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: track + 8)
            HStack {
                Text(NXFormat.clock(bounds.from))
                Spacer()
                Text(NXFormat.clock(bounds.to))
            }
            .font(NX.mono(NXType.micro))
            .foregroundStyle(NX.textTertiary)
        }
        .accessibilityHidden(true)
    }

    private var bounds: (from: Date, to: Date) {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: now)
        func hour(_ value: Int) -> Date { calendar.date(byAdding: .hour, value: value, to: day) ?? day }
        let first = sessions.map(\.startedAt).min().map { calendar.component(.hour, from: max($0, day)) } ?? 7
        let lastDate = max(sessions.map { $0.endedAt ?? now }.max() ?? now, now)
        let last = calendar.isDate(lastDate, inSameDayAs: day) ? calendar.component(.hour, from: lastDate) + 1 : 24
        return (hour(min(7, first)), hour(min(24, max(21, last))))
    }
}

/// Today's sessions, newest last, each its task, list and span, and the
/// minutes it recorded.
private struct NXWorkSessions: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextLibrary) private var library
    let sessions: [WorkSession]
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NXCapsTitle(text: "Sessions").padding(.bottom, 8)
            ForEach(sessions, id: \.id) { session in
                HStack(alignment: .top, spacing: 10) {
                    NXWorkRowGlyph(list: library.list(session.listID))
                    NXWorkRowText(title: session.title.isEmpty ? "Task" : session.title,
                                  detail: "\(NXFormat.clock(session.startedAt))–\(session.endedAt.map(NXFormat.clock) ?? "now")")
                    Text(NXFormat.minutes(Int(env.calendar.recordedMinutes(for: session, now: now).rounded())))
                        .font(.system(size: NXType.callout, weight: .semibold))
                        .foregroundStyle(NX.textSecondary)
                        .monospacedDigit()
                        .frame(minWidth: 36, alignment: .trailing)
                }
                .padding(.vertical, 7)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// The Work page's two columns: the cards, and at 288pt beside them the
/// planned queue and sessions, as Today's schedule sits beside its tasks.
/// Once both don't fit, the queue and sessions go under the cards.
private struct NXWorkColumns: Layout {
    private let main: CGFloat = 400
    private let side: CGFloat = 288
    private let gap: CGFloat = 32
    private let stackedGap: CGFloat = 32

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(width: proposal.width, subviews: subviews)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat?, subviews: Subviews) -> [CGRect] {
        guard subviews.count == 2 else { return [] }
        let width = width.flatMap { $0.isFinite ? $0 : nil } ?? main + gap + side
        func height(_ index: Int, _ width: CGFloat) -> CGFloat {
            subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        if width >= main + gap + side {
            let left = width - gap - side
            return [CGRect(x: 0, y: 0, width: left, height: height(0, left)),
                    CGRect(x: left + gap, y: 0, width: side, height: height(1, side))]
        }
        let top = height(0, width)
        return [CGRect(x: 0, y: 0, width: width, height: top),
                CGRect(x: 0, y: top + stackedGap, width: width, height: height(1, width))]
    }
}
