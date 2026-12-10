//
//  NextWork.swift
//  openlist
//

import SwiftData
import SwiftUI

// MARK: - Work

/// The work in hand as a page, the iPhone's and iPad's Work tab on the Mac:
/// one card, the task on now (or next) with its timer and controls, over
/// the queue still planned for today and the sessions recorded, beside the
/// day itself: a full-height column of the hours from 07:00 to 21:00 with
/// the work recorded down a rail and the day's planned slots beside it, as
/// a wide iPad's Work grows its Worked today strip into the day's hours
/// (`OLDayColumn`) and as Today sets its schedule beside its tasks. The
/// toolbar's notch stands down while this page shows the same clock. The
/// Work panel the notch opens shows the same task; this is its home in the
/// sidebar.
struct NextWorkScreen: View {
    @Environment(AppEnvironment.self) private var env
    @State private var choosingTask = false
    @State private var movingBlock: PlannedBlock?

    /// Above the columns: the page's top margin, its header and the gap
    /// under it. Below them, the bottom margin the day column ends at.
    private static let top: CGFloat = 26 + 56 + 22
    private static let bottom: CGFloat = 32

    var body: some View {
        GeometryReader { page in
            TimelineView(.periodic(from: .now, by: 20)) { context in
                let now = context.now
                let sessions = Self.sessions(env.store.workSessions(), on: now)
                let minutes = sessions.reduce(0) { $0 + env.calendar.recordedMinutes(for: $1, now: now) }
                let planned = Self.planned(env.calendar.visibleBlocks, now: now, working: env.calendar.selectedWorkTask?.id)
                NXPage(bottomPadding: Self.bottom) {
                    NXScreenHeader(tile: .icon("timer"), place: .amber, title: "Work",
                                   subtitle: now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    NXWorkColumns {
                        VStack(alignment: .leading, spacing: 28) {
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
                            .modifier(NXWorkCard())
                            NXWorkPlanned(blocks: planned, now: now)
                                .padding(.horizontal, 4)
                            if !sessions.isEmpty {
                                NXWorkSessions(sessions: sessions, now: now)
                                    .padding(.horizontal, 4)
                            }
                        }
                        // The day, down to the page's foot.
                        NXWorkDay(sessions: sessions, blocks: Self.day(env.calendar.visibleBlocks, now: now),
                                  minutes: Int(minutes.rounded()), now: now,
                                  height: page.size.height - Self.top - Self.bottom)
                    }
                    .padding(.top, 22)
                }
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

    /// Every slot on today, done, under way and to come, for the day column.
    static func day(_ blocks: [PlannedBlock], now: Date) -> [PlannedBlock] {
        blocks.filter { Calendar.current.isDate($0.start, inSameDayAs: now) }.sorted { $0.start < $1.start }
    }
}

/// The Work page's card: the phone's dashboard card, `NX.card` on the
/// paper.
private struct NXWorkCard: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NX.card, in: shape)
            .clipShape(shape)
            .nxCardShadow(radius: 14)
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

/// The Work page's two columns: the card and its lists, and at 320pt beside
/// them the day, as Today's schedule sits beside its tasks. Once both don't
/// fit, the day goes under the lists.
private struct NXWorkColumns: Layout {
    private let main: CGFloat = 400
    private let side: CGFloat = 320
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

// MARK: - The day

/// Today's hours as a column, the Worked today strip grown to the page's
/// height, as a wide iPad's Work draws it (`OLDayColumn`): the minutes worked
/// over it, then the hours from 07:00 to 21:00 (earlier or later for work or
/// a slot outside them) with the work recorded as flat segments down a rail
/// beside the hours, empty rail time not worked, and the day's planned slots
/// beside the rail as the Calendar draws them (`NXSessionLook`): done, under
/// way and to come, side by side where they overlap. The now line runs
/// across both. A chart, not a control: nothing on the rail is round enough
/// to read as a knob. A slot opens its task.
private struct NXWorkDay: View {
    @Environment(\.nextStyle) private var style
    let sessions: [WorkSession]
    let blocks: [PlannedBlock]
    let minutes: Int
    let now: Date
    /// The height it fills, header and key included.
    let height: CGFloat

    /// The hours' labels, as Today's schedule's.
    static let gutter: CGFloat = 44
    static let rail: CGFloat = 8
    static let railGap: CGFloat = 6
    /// Room above the first hour line and below the last for their labels.
    static let labelRoom: CGFloat = 7
    /// The header's and key's lines and the gaps around the hours.
    private static let chrome: CGFloat = 16 + 12 + 12 + 14 + 2 * labelRoom
    /// The fewest points an hour gets; below that the page scrolls.
    static let minimumHour: CGFloat = 26

    var body: some View {
        let hours = hours
        let hourHeight = max(Self.minimumHour, (height - Self.chrome) / CGFloat(max(1, hours.count - 1)))
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                NXCapsTitle(text: "Worked today")
                Spacer(minLength: 8)
                Text(summary)
                    .font(.system(size: NXType.callout, weight: .semibold))
                    .foregroundStyle(minutes > 0 ? NX.textSecondary : NX.textTertiary)
                    .monospacedDigit()
                    .contentTransition(NXMotion.number(style))
                    .lineLimit(1)
            }
            .frame(height: 16)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Worked today")
            .accessibilityValue(minutes > 0 ? "\(minutes) minutes, \(sessionCount)" : "Nothing recorded yet")
            NXWorkDayGrid(sessions: sessions, blocks: blocks, now: now, hours: hours, hourHeight: hourHeight)
                .padding(.vertical, Self.labelRoom)
            key
        }
    }

    /// What the rail and the slots are, for the eye; VoiceOver hears each
    /// slot named and the minutes over it.
    private var key: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(NX.ink).frame(width: 6, height: 12)
                Text("Worked")
            }
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(NX.surface)
                    .overlay { RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(NX.ink(0.3), lineWidth: 1) }
                    .frame(width: 16, height: 12)
                Text("Planned")
            }
        }
        .font(.system(size: NXType.caption, weight: .medium))
        .foregroundStyle(NX.textTertiary)
        .padding(.leading, Self.gutter + Self.railGap)
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    private var sessionCount: String { sessions.count == 1 ? "1 session" : "\(sessions.count) sessions" }

    /// "40 min · 1 session", "1h 25m · 3 sessions", or that nothing has been.
    private var summary: String {
        guard minutes > 0 || !sessions.isEmpty else { return "Nothing recorded yet" }
        return "\(minutes < 60 ? "\(minutes) min" : NXFormat.minutes(minutes)) · \(sessionCount)"
    }

    /// 07:00 to 21:00, from the earlier of 07:00 and the first work's or
    /// slot's hour to the later of 21:00 and the hour after the last, or now.
    private var hours: ClosedRange<Int> {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: now)
        let starts = sessions.map(\.startedAt) + blocks.map(\.start)
        let ends = sessions.map { $0.endedAt ?? now } + blocks.map(\.end) + [now]
        let first = starts.filter { $0 >= day }.min().map { calendar.component(.hour, from: $0) } ?? 7
        let lastDate = ends.max() ?? now
        let last = calendar.isDate(lastDate, inSameDayAs: day)
            ? calendar.component(.hour, from: lastDate) + (calendar.component(.minute, from: lastDate) > 0 ? 1 : 0) : 24
        return min(7, first)...min(24, max(21, last))
    }
}

/// The day column's hours: their lines and labels, the rail of work
/// recorded, the slots and the now line.
private struct NXWorkDayGrid: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.displayScale) private var displayScale
    let sessions: [WorkSession]
    let blocks: [PlannedBlock]
    let now: Date
    let hours: ClosedRange<Int>
    let hourHeight: CGFloat

    private var height: CGFloat { CGFloat(hours.upperBound - hours.lowerBound) * hourHeight }

    /// Where `time` falls by the clock, clamped to the hours drawn.
    private func top(_ time: Date) -> CGFloat {
        let day = Calendar.current.startOfDay(for: now)
        let hour = CalendarOverlapLayout.hours(time, on: day, calendar: .current)
        return CGFloat(min(max(hour, Double(hours.lowerBound)), Double(hours.upperBound)) - Double(hours.lowerBound)) * hourHeight
    }

    var body: some View {
        let nowHour = CalendarOverlapLayout.hours(now, on: Calendar.current.startOfDay(for: now), calendar: .current)
        let nowY: CGFloat? = nowHour >= Double(hours.lowerBound) && nowHour <= Double(hours.upperBound) ? top(now) : nil
        let layout = arrange()
        let railX = NXWorkDay.gutter + NXWorkDay.railGap
        let slotsX = railX + NXWorkDay.rail + NXWorkDay.railGap
        HStack(alignment: .top, spacing: 0) {
            gutter(nowY: nowY)
                .frame(width: NXWorkDay.gutter, height: height, alignment: .topTrailing)
            GeometryReader { geo in
                let width = geo.size.width
                let slots = max(0, width - slotsX + NXWorkDay.gutter)
                ZStack(alignment: .topLeading) {
                    // What's gone by today, a shade darker.
                    if let nowY { NX.ink(0.018).frame(height: nowY) }
                    ForEach(Array(hours), id: \.self) { hour in
                        Rectangle().fill(NX.ink(0.07))
                            .frame(height: 1 / displayScale)
                            .offset(y: CGFloat(hour - hours.lowerBound) * hourHeight)
                    }
                    rail
                        .offset(x: railX - NXWorkDay.gutter)
                    // The now line runs between the slots, not through
                    // their words, as Today's schedule's does; its dot on
                    // the rail stays on top.
                    if let nowY {
                        Rectangle().fill(NX.red)
                            .frame(width: max(0, width - (railX - NXWorkDay.gutter)), height: 1.5)
                            .offset(x: railX - NXWorkDay.gutter, y: nowY - 0.75)
                            .allowsHitTesting(false)
                    }
                    ForEach(blocks) { block in
                        if let slot = layout[block.id] {
                            let lane = slots / CGFloat(max(1, slot.laneCount))
                            NXWorkDaySlot(block: block, now: now, height: slot.height, width: lane - 4)
                                .frame(width: max(0, lane - 4), height: slot.height)
                                .offset(x: slotsX - NXWorkDay.gutter + CGFloat(slot.lane) * lane, y: slot.top)
                        }
                    }
                    if let nowY {
                        Circle().fill(NX.red)
                            .frame(width: 7, height: 7)
                            .offset(x: railX - NXWorkDay.gutter + NXWorkDay.rail / 2 - 3.5, y: nowY - 3.5)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: width, height: height, alignment: .topLeading)
            }
            .frame(height: height)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today’s hours")
    }

    /// The work recorded: flat segments down a rail, its empty time not
    /// worked, in the accent's mark.
    private var rail: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        return ZStack(alignment: .top) {
            shape.fill(NX.track)
            ForEach(sessions, id: \.id) { session in
                let from = top(session.startedAt)
                Rectangle()
                    .fill(style.accentMark)
                    .frame(height: max(2, top(session.endedAt ?? now) - from))
                    .offset(y: from)
            }
        }
        .frame(width: NXWorkDay.rail, height: height, alignment: .top)
        .clipShape(shape)
        .accessibilityHidden(true)
    }

    private func gutter(nowY: CGFloat?) -> some View {
        ZStack(alignment: .topTrailing) {
            ForEach(Array(hours), id: \.self) { hour in
                Text(String(format: "%02d:00", hour % 24))
                    .font(.system(size: NXType.micro, weight: .medium).monospacedDigit())
                    .foregroundStyle(NX.textQuaternary)
                    .padding(.trailing, 8)
                    .offset(y: CGFloat(hour - hours.lowerBound) * hourHeight - 6)
                    // A label the now pill sits on gives way to it.
                    .opacity(nowY.map { abs($0 - CGFloat(hour - hours.lowerBound) * hourHeight) < 15 } == true ? 0 : 1)
                    .accessibilityHidden(true)
            }
            if let nowY {
                Text(NXFormat.clock(now))
                    .font(.system(size: NXType.micro, weight: .semibold).monospacedDigit())
                    .foregroundStyle(NX.onPrimary)
                    .padding(.vertical, 2)
                    .padding(.horizontal, 4)
                    .background(NX.red, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(.trailing, 4)
                    .offset(y: nowY - 7.5)
                    .accessibilityLabel("Now, \(NXFormat.clock(now))")
            }
        }
    }

    /// Lanes over the slots' times, as the Calendar's day column has them.
    private func arrange() -> [String: CalendarOverlapLayout.Placement] {
        let y = { (time: Date) in Double(top(time)) }
        return Dictionary(CalendarOverlapLayout.arrange(blocks.map { .block($0, y: y) }).map { ($0.id, $0) },
                          uniquingKeysWith: { first, _ in first })
    }
}

/// A slot on the day column, as the Calendar and Today draw it
/// (`NXSessionLook`): its title on one line, with its start trailing where
/// it's short and its span under it where it's tall. A click opens its task.
private struct NXWorkDaySlot: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.nextStyle) private var style
    @Environment(\.nextLibrary) private var library
    @Environment(\.colorScheme) private var colorScheme
    let block: PlannedBlock
    let now: Date
    let height: CGFloat
    let width: CGFloat
    @State private var hovering = false

    var body: some View {
        let task = env.store.block(id: block.taskID)
        let done = block.isCompleted || task?.isCompleted == true
        let working = block.isActive || env.calendar.pausedBlockID == block.id
        let missed = !block.isActive && !done && block.end <= now
        let look = NXSessionLook(working: working, done: done, missed: missed, listColor: library.list(task?.listID)?.nxColor,
                                 accent: style.accent, onAccent: style.onAccent,
                                 raised: NXSessionLook.raises(colorScheme, style))
        let title = task?.displayTitle ?? block.titleSnapshot ?? "Task"
        let span = "\(NXFormat.clock(block.start))–\(NXFormat.clock(block.end))"
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Group {
                    if done {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(NX.green)
                    } else {
                        Image(systemName: "circle").foregroundStyle(look.circle)
                    }
                }
                .font(.system(size: NXType.caption, weight: .medium))
                .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: NXType.caption, weight: .semibold))
                    .strikethrough(done)
                    .foregroundStyle(look.foreground)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if height < 34, width >= 150 {
                    Text(NXFormat.clock(block.start))
                        .font(.system(size: NXType.micro, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(look.detail)
                        .fixedSize()
                }
            }
            if height >= 34 {
                Text(working ? "\(span) · working" : span)
                    .font(.system(size: NXType.micro, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(look.detail)
                    .padding(.leading, 17)
            }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .padding(.leading, look.rule != nil ? 3 : 0)
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(look.fill, in: shape)
        // Solid under a done or missed slot's tint, so the now line passes under it.
        .background(NX.card, in: shape)
        .overlay(shape.strokeBorder(look.ring, lineWidth: 1))
        .overlay {
            if missed { shape.strokeBorder(NXSessionLook.missedDash, style: StrokeStyle(lineWidth: 1, dash: [3, 2])) }
        }
        .overlay(alignment: .leading) {
            if let rule = look.rule { Rectangle().fill(rule).frame(width: 3) }
        }
        .clipShape(shape)
        .brightness(hovering ? -0.03 : 0)
        .contentShape(shape)
        .onHover { hovering = $0 }
        .onTapGesture { env.workbench.inspect(block.taskID) }
        .help("\(title) · \(span)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([span, done ? "done" : working ? "working" : missed ? "missed" : "planned"].joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { env.workbench.inspect(block.taskID) }
    }
}
