//
//  WidgetParts.swift
//  OpenlistWidget
//

import AppIntents
import SwiftUI
import WidgetKit

// The parts every 2030 widget is built from: the day's ring, the open
// checkbox ring and its row, the Next block and its ▶. Compiled into the Mac
// and iPhone widget extensions alike.

// MARK: - Ring

/// Today's ring, and a list's: a ring with a pie inside that fills from
/// twelve o'clock as the day's (or the list's) tasks are done, the icon the
/// iPhone dock and the Mac sidebar draw. The artboard sizes it 44 (r 19,
/// stroke 3, pie 15), 36 (r 15, stroke 3, pie 11) and 18 (r 7, stroke 2,
/// pie 4): the ring's centre line a stroke in from the edge, the pie a
/// stroke and a point inside that line (`RingGeometry`).
///
/// Between timeline entries the pie's sweep animates to its new value.
struct DayRing: View {
    let fraction: Double
    var size: CGFloat = 44
    /// Defaults to the ink; a list's ring wears the list's colour.
    var color: Color?
    /// Defaults to the artboard's 3, 2 under 30 points; the Lock Screen's
    /// larger ring takes more.
    var lineWidth: CGFloat?

    var body: some View {
        let ring = RingGeometry(size: size, lineWidth: lineWidth)
        let stroke = ring.stroke, pie = ring.pie
        let value = min(1, max(0, fraction.isFinite ? fraction : 0))
        ZStack {
            Circle()
                .inset(by: stroke)
                .stroke(lineWidth: stroke)
            PieShape(fraction: value)
                .frame(width: pie, height: pie)
        }
        .foregroundStyle(color ?? style.ink)
        .frame(width: size, height: size)
        .widgetAccentable()
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.6), value: value)
        .accessibilityHidden(true)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.widgetStyle) private var style
}

/// A pie from twelve o'clock, clockwise, whose sweep animates.
nonisolated struct PieShape: Shape {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard fraction > 0 else { return Path() }
        if fraction >= 1 { return Path(ellipseIn: rect) }
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.move(to: centre)
        path.addArc(center: centre, radius: min(rect.width, rect.height) / 2, startAngle: .degrees(-90),
                    endAngle: .degrees(-90 + 360 * fraction), clockwise: false)
        path.closeSubpath()
        return path
    }
}

// MARK: - Tasks

/// The open checkbox ring, 18 points with a 1.5-point tertiary stroke.
/// Tapping it ticks the task off (or reopens it) through `ToggleTaskIntent`,
/// in the app, without opening it.
///
/// A toggle rather than a button, so the system draws it ticked the moment
/// it's tapped, while the intent runs and until the reload after it slides
/// the row away. A tick queued for the app (`TaskCheck.closing`) draws the same.
struct TaskCheckbox: View {
    let item: WidgetSnapshot.Item
    let check: TaskCheck
    @Environment(\.widgetStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(item: WidgetSnapshot.Item, state: WidgetState) {
        self.item = item
        check = state.check(for: item)
    }

    var body: some View {
        Toggle(isOn: check != .open, intent: ToggleTaskIntent(taskID: item.id, occurrenceID: item.occurrenceID, completed: check == .open)) {
            Text(check == .open ? "Complete \(item.title)" : "Reopen \(item.title)")
        }
        .toggleStyle(CheckRingStyle(style: style, reduceMotion: reduceMotion))
    }
}

/// The ring while open; ticked, the ink disc with its tick springs in, or
/// fades in with Reduce Motion.
private struct CheckRingStyle: ToggleStyle {
    let style: WidgetStyle
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            if configuration.isOn {
                // Only the disc is accentable: a tinted tick would vanish
                // into the tinted disc behind it.
                Circle().fill(style.ink).widgetAccentable()
                Image(systemName: "checkmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(style.onInk)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
            } else {
                Circle().strokeBorder(style.faint, lineWidth: style.ringWidth)
            }
        }
        .frame(width: 18, height: 18)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .bouncy(duration: 0.35), value: configuration.isOn)
        // A 28-point target round the 18-point ring, without moving the title.
        .contentShape(Rectangle().inset(by: -5))
    }
}

/// A task row: the ring, the title in 14, and what ends Today's rows (a time
/// today, a red deadline, the day a late task was planned for). 30 tall.
/// Where a widget can hold more than one link, the title opens the task.
struct TaskLine: View {
    let item: WidgetSnapshot.Item
    let state: WidgetState
    var showsTrailing = true
    /// Small widgets open only their own URL; there the title isn't a link.
    var linksTitle = true
    /// A narrow column's row: a red deadline is its flag alone, so the
    /// title keeps the room.
    var compactTrailing = false
    @Environment(\.widgetStyle) private var style
    @Environment(\.dynamicTypeSize) private var typeSize

    /// 30 points at the default text size, as the artboard's rows.
    static func height(_ typeSize: DynamicTypeSize) -> CGFloat {
        (30 * WidgetType.scale(typeSize)).rounded()
    }

    var body: some View {
        let check = state.check(for: item)
        HStack(spacing: 10) {
            TaskCheckbox(item: item, state: state)
            Group {
                if linksTitle {
                    AppLink(.task(item.id)) { details(check) }
                } else {
                    details(check)
                }
            }
            // While a tick's intent runs in the app, the system dims the
            // row's words, until the reload that follows settles it out.
            .invalidatableContent()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
        }
        .frame(height: Self.height(typeSize))
        // A tick queued for the app has no intent running, so the row dims
        // itself until the app applies it.
        .opacity(check == .closing ? 0.45 : 1)
    }

    private func details(_ check: TaskCheck) -> some View {
        HStack(spacing: 8) {
            Text(item.title)
                .widgetFont(14)
                .foregroundStyle(check == .open ? style.ink : style.sub)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showsTrailing, check == .open, let trailing = state.rowTrailing(for: item) {
                HStack(spacing: 4) {
                    if trailing.isDeadline {
                        Image(systemName: "flag")
                            .widgetFont(10, .medium)
                    }
                    if !(compactTrailing && trailing.isDeadline) {
                        Text(trailing.text)
                    }
                }
                .widgetFont(12, .regular, digits: true)
                .foregroundStyle(trailing.isDeadline ? style.deadline : style.sub)
                .lineLimit(1)
                .fixedSize()
            }
        }
        .contentShape(Rectangle())
    }

    private var spoken: String {
        var parts = [item.title]
        if let trailing = state.rowTrailing(for: item) {
            parts.append(trailing.isDeadline ? "due \(trailing.text)" : trailing.text)
        }
        if item.isFlagged { parts.append("flagged") }
        if item.isEvening { parts.append("tonight") }
        return parts.joined(separator: ", ")
    }
}

/// Rows that leave move right and fade, as a finished task slides away on
/// Today; new ones fade in. With Reduce Motion both only fade. Applied
/// between timeline entries.
extension AnyTransition {
    static func widgetRow(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .opacity, removal: .move(edge: .trailing).combined(with: .opacity))
    }
}

extension Animation {
    /// Lists between entries: a spring, or a short fade with Reduce Motion.
    static func widgetList(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .smooth
    }
}

// MARK: - Next

/// "Next · 14:00" over the task's title in bold: the Today and Up next
/// widgets' block. A recording adds its clock to the eyebrow, live.
struct NextBlock: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let next: DayNext
    var titleSize: CGFloat = 15
    var titleLines = 3
    @Environment(\.widgetStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            eyebrow
                .widgetFont(12, .semibold, digits: true)
                .foregroundStyle(style.ink)
                .lineLimit(1)
            Text(next.title)
                .widgetFont(titleSize, .semibold)
                .lineSpacing(titleSize * 0.25 - 3)
                .foregroundStyle(next.phase == .clear ? style.sub : style.ink)
                .lineLimit(titleLines)
                .minimumScaleFactor(0.85)
                .contentTransition(.opacity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(next.spoken)
    }

    /// A recording counts its round down, "Now · 18:42", on the widget's
    /// own clock; paused, it holds what's left.
    @ViewBuilder private var eyebrow: some View {
        if let round = next.pomodoro {
            if round.phase == .rest {
                Text("Break · \(LiveClock.countdown(to: round.end, from: round.start))")
            } else if round.isPaused {
                Text("Paused · \(Pomodoro.clock(round.remaining(at: next.now)))")
            } else {
                Text("Now · \(LiveClock.countdown(to: round.end, from: round.start))")
            }
        } else {
            Text(next.eyebrow)
                .contentTransition(reduceMotion ? .opacity : .numericText())
        }
    }
}

/// ▶ in a 32-point well: Start for what's next, Pause while it records,
/// Resume while paused. Runs in the app through the existing work intents.
struct PlayButton: View {
    let next: DayNext
    var size: CGFloat = 32
    @Environment(\.widgetStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let taskID = next.taskID, let occurrenceID = next.occurrenceID, next.canPlay {
            Group {
                switch next.phase {
                case .working:
                    Button(intent: PauseWorkIntent(taskID: taskID, occurrenceID: occurrenceID)) { glyph("pause.fill") }
                        .accessibilityLabel("Pause \(next.title)")
                case .paused:
                    Button(intent: ResumeWorkIntent(taskID: taskID, occurrenceID: occurrenceID)) { glyph("play.fill") }
                        .accessibilityLabel("Resume \(next.title)")
                default:
                    Button(intent: StartWorkIntent(taskID: taskID, occurrenceID: occurrenceID)) { glyph("play.fill") }
                        .accessibilityLabel("Start focus on \(next.title)")
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .widgetFont(size * 0.3, .semibold)
            .foregroundStyle(style.ink)
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            .frame(width: size, height: size)
            .background(Circle().fill(style.wellStrong))
            .contentShape(Circle())
    }
}

// MARK: - Today

/// The day's ring, filling as Today's tasks are done; VoiceOver hears the
/// count.
struct TodayRing: View {
    let state: WidgetState
    var size: CGFloat = 44

    var body: some View {
        let progress = state.dayProgress
        DayRing(fraction: state.dayFraction, size: size)
            .accessibilityElement()
            .accessibilityLabel("Today")
            .accessibilityValue(progress.total == 0 ? "Nothing due" : "\(progress.done) of \(progress.total) done")
    }
}

/// Today's open tasks in Today's order, each with its ring, after the one
/// Next shows, `limit` rows at most. `showsTonight` sets Tonight's apart
/// under the moon, as Today ends; otherwise they follow the rest.
struct DayRows: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: WidgetState
    let excluding: UUID?
    let limit: Int
    var showsTonight = false
    var linksTitles = true
    /// Narrow rows: a deadline is its flag alone.
    var compactTrailing = false
    @Environment(\.widgetStyle) private var style

    var body: some View {
        let rows = state.dayRows(excluding: excluding)
        let day = rows.filter { !$0.isEvening }
        let tonight = showsTonight ? rows.filter(\.isEvening) : []
        let dayShown = Array((showsTonight ? day : rows).prefix(tonight.isEmpty ? limit : max(1, limit - min(2, tonight.count + 1))))
        let tonightShown = Array(tonight.prefix(max(0, limit - dayShown.count - 1)))
        VStack(alignment: .leading, spacing: 0) {
            if rows.isEmpty {
                Text(state.snapshot.completedTodayCount > 0 ? "Nothing else today" : "Nothing else planned")
                    .widgetFont(14)
                    .foregroundStyle(style.sub)
                    .frame(height: 30)
            }
            ForEach(dayShown, id: \.occurrenceID) { item in
                TaskLine(item: item, state: state, linksTitle: linksTitles, compactTrailing: compactTrailing)
                    .transition(.widgetRow(reduceMotion: reduceMotion))
            }
            if !tonightShown.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "moon")
                        .widgetFont(11, .medium)
                    Text("Tonight")
                        .widgetFont(12, .semibold)
                }
                .foregroundStyle(style.sub)
                .frame(height: 26, alignment: .bottom)
                .padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
                ForEach(tonightShown, id: \.occurrenceID) { item in
                    TaskLine(item: item, state: state, linksTitle: linksTitles, compactTrailing: compactTrailing)
                        .transition(.widgetRow(reduceMotion: reduceMotion))
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.widgetList(reduceMotion: reduceMotion), value: rows.map(\.occurrenceID))
    }
}

// MARK: - Clocks

/// A clock that ticks on its own between timeline entries. The render
/// harness has no live source, so there it draws the entry's moment.
enum LiveClock {
    /// Counting up from `origin`: "4:02", "1:02:05".
    static func text(from origin: Date, now: Date) -> Text {
        #if WIDGET_RENDER
        Text(stopwatch(max(0, renderNow.timeIntervalSince(origin))))
        #else
        Text(timerInterval: origin...Date.distantFuture, countsDown: false, showsHours: true)
        #endif
    }

    /// Counting down to `end`: "18:42".
    static func countdown(to end: Date, from start: Date) -> Text {
        #if WIDGET_RENDER
        Text(stopwatch(max(0, end.timeIntervalSince(renderNow))))
        #else
        Text(timerInterval: start...max(start, end), countsDown: true, showsHours: false)
        #endif
    }

    /// "18:42", "1:02:05".
    static func stopwatch(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded(.down))
        return whole >= 3600 ? String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60)
            : String(format: "%d:%02d", whole / 60, whole % 60)
    }

    #if WIDGET_RENDER
    /// The render case's moment, set by the harness before it draws.
    nonisolated(unsafe) static var renderNow = Date.now
    #endif

    /// The moment a still part is drawn at: now, or the render case's.
    static var now: Date {
        #if WIDGET_RENDER
        renderNow
        #else
        .now
        #endif
    }
}

// MARK: - Links and empty states

/// Opens Openlist at `link` when tapped.
///
/// Use this instead of `Link`. `ImageRenderer` cannot draw a `Link` (it
/// renders a placeholder), so the render harness builds with `WIDGET_RENDER`
/// and draws only the label.
struct AppLink<Label: View>: View {
    let link: WidgetLink
    private let label: Label

    init(_ link: WidgetLink, @ViewBuilder label: () -> Label) {
        self.link = link
        self.label = label()
    }

    var body: some View {
        #if WIDGET_RENDER
        label
        #else
        Link(destination: link.url) { label }
        #endif
    }
}

/// No snapshot yet, or one days old: the widget asks for the app rather than
/// call the day clear.
struct OpenAppPrompt: View {
    var isOutdated = false
    @Environment(\.widgetStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            DayRing(fraction: 0, size: 36)
            Spacer(minLength: 0)
            Text("Open Openlist")
                .widgetFont(15, .semibold)
            Text(isOutdated ? "to bring today up to date" : "to see your day here")
                .widgetFont(13)
                .foregroundStyle(style.sub)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}
