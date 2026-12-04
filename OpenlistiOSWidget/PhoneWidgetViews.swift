//
//  PhoneWidgetViews.swift
//  OpenlistiOSWidget
//

import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Today

/// The dock's screen colours (`PhoneTab.identity` in the app), so a widget
/// wears its screen's set: since the palette went to ink, the ink on a quiet
/// neutral, the same for both.
extension OLCollectionColor {
    static let today = OLCollectionColor(index: 3)
    static let inbox = OLCollectionColor(index: 1)
}

struct TodayWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let palette = OLPalette(scheme, contrast: contrast)
        Group {
            switch family {
            case .systemMedium: TodayMedium(entry: entry, palette: palette)
            case .accessoryCircular: TodayRing(entry: entry, palette: palette)
            default: TodaySmall(entry: entry, palette: palette)
            }
        }
        .containerBackground(for: .widget) {
            // A dashboard's card: a glance at progress, as Fitness's widgets are.
            if family == .accessoryCircular { AccessoryWidgetBackground() } else { palette.card }
        }
        // Words follow the text size, as widgets should (Widgets › Displaying
        // text in widgets), up to the largest a small widget's layout holds.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .widgetURL(WidgetLink.today.url)
    }
}

/// 0.5 s: an ink ring part-way round, the serif Today, and the next thing's
/// time in the ink. The ring is the day's progress; the sentence under the
/// title says what it means ("2 of 12 done").
private struct TodaySmall: View {
    let entry: SnapshotEntry
    let palette: OLPalette

    var body: some View {
        let state = entry.state
        let progress = state.phoneTodayProgress
        let next = WidgetNext(state: state)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                WidgetRing(value: state.phoneTodayFraction, palette: palette, lineWidth: 7) {
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette.collection(.today).text)
                }
                // A graphic, so it keeps its size: the words below take the
                // room larger text needs.
                .frame(width: 54, height: 54)
                .accessibilityHidden(true)
                Spacer(minLength: 4)
                Text(shortDay(state.now, calendar: state.calendar))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.muted)
            }
            Spacer(minLength: 4)
            Text("Today")
                .font(OLSerif.fixed(size: 26))
                .foregroundStyle(palette.ink)
            Group {
                if entry.isPlaceholder {
                    Text("Open Openlist").foregroundStyle(palette.muted)
                } else {
                    progressLine(progress)
                }
            }
            .font(.footnote)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if let next {
                let time = Text(next.time).font(.widgetFigure(.caption, weight: .semibold))
                    .foregroundStyle(palette.accentText)
                Text("\(time) \(Text(next.title).foregroundStyle(palette.ink))")
                    .font(.caption)
                    .lineLimit(1)
                    .padding(.top, 5)
            }
        }
    }

    /// "2 of 12 done", the count in the rounded figure.
    private func progressLine(_ progress: (done: Int, total: Int)) -> Text {
        let done = Text("\(progress.done)").font(.widgetFigure(.subheadline)).foregroundStyle(palette.ink)
        return Text("\(done) of \(progress.total) done").foregroundStyle(palette.muted)
    }

    private func shortDay(_ date: Date, calendar: Calendar) -> String {
        "\(CompactText.weekday(date, calendar: calendar)) \(calendar.component(.day, from: date))"
    }
}

/// 0.5 s: the ring and two rounded figures on the left, the next tasks to
/// tick on the right.
private struct TodayMedium: View {
    let entry: SnapshotEntry
    let palette: OLPalette

    var body: some View {
        let state = entry.state
        let progress = state.phoneTodayProgress
        let rows = state.phoneTodayRows(limit: 4)
        let overdue = state.snapshot.overdueCount
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(WidgetFormat.weekdayName(state.now, calendar: state.calendar))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.collection(.today).text)
                Text("Today")
                    .font(OLSerif.fixed(size: 26))
                    .foregroundStyle(palette.ink)
                Spacer(minLength: 6)
                HStack(alignment: .center, spacing: 8) {
                    WidgetRing(value: state.phoneTodayFraction, palette: palette, lineWidth: 5)
                        .frame(width: 34, height: 34)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        figureLine(progress.total - progress.done, "open", tint: palette.ink)
                        figureLine(overdue, "overdue", tint: overdue > 0 ? palette.danger : palette.muted)
                    }
                    .font(.caption)
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .combine)
            }
            .frame(width: 104, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if rows.isEmpty {
                    Text(entry.isPlaceholder ? "Open Openlist to see today." : "Today is clear.")
                        .font(.footnote)
                        .foregroundStyle(palette.muted)
                        .frame(maxHeight: .infinity)
                } else {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                        TodayWidgetRow(item: item, state: state, palette: palette, separator: index < rows.count - 1)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// "10 open": the figure rounded and in its colour, its word small.
    private func figureLine(_ value: Int, _ word: String, tint: Color) -> Text {
        let figure = Text("\(value)").font(.widgetFigure(.subheadline)).foregroundStyle(tint)
        return Text("\(figure) \(word)")
    }
}

/// A task in the medium widget: a checkbox that ticks it off in the app, its
/// title, and its time today in the accent.
private struct TodayWidgetRow: View {
    let item: WidgetSnapshot.Item
    let state: WidgetState
    let palette: OLPalette
    let separator: Bool

    var body: some View {
        let check = state.check(for: item)
        let late = item.isOverdue(at: state.now, calendar: state.calendar)
        HStack(spacing: 10) {
            Button(intent: ToggleTaskIntent(taskID: item.id, occurrenceID: item.occurrenceID, completed: check == .open)) {
                WidgetCheckbox(done: check != .open, late: late, palette: palette)
            }
            .buttonStyle(.plain)
            // The circle alone says nothing to VoiceOver; the Mac widget's toggle reads the same.
            // A late task's red ring is said in words too.
            .accessibilityLabel(check == .open ? "Complete \(item.title)" : "Reopen \(item.title)")
            .accessibilityValue(check == .open && late ? "Overdue" : "")
            // The title opens its task, as the Mac's rows do (Widgets › Adding
            // interactivity: "Deep link to details and actions that directly
            // relate to the widget's content").
            Link(destination: WidgetLink.task(item.id).url) {
                text(done: check != .open)
                    .font(.footnote)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 34)
        .overlay(alignment: .bottom) {
            if separator { Rectangle().fill(palette.line).frame(height: 1) }
        }
    }

    private func text(done: Bool) -> Text {
        let title = Text(item.title).foregroundStyle(done ? palette.muted : palette.ink).strikethrough(done)
        guard !done, let time = time else { return title }
        return Text("\(title) \(Text(time).foregroundStyle(palette.accentText))")
    }

    /// Its slot today, else the time it's due today.
    private var time: String? {
        let calendar = state.calendar
        if let block = state.snapshot.agenda.first(where: { $0.taskID == item.id && calendar.isDate($0.start, inSameDayAs: state.now) }) {
            return WidgetFormat.clock(block.start, calendar: calendar)
        }
        guard item.includesTime, let due = item.dueDate, calendar.isDate(due, inSameDayAs: state.now) else { return nil }
        return WidgetFormat.clock(due, calendar: calendar)
    }
}

/// The Lock Screen's ring: the system's capacity gauge, which the Lock
/// Screen draws in its own vibrant tone, closing round "2/12" in the
/// rounded figure. Where an accessory is drawn in full colour it wears the
/// brand's gradient.
private struct TodayRing: View {
    let entry: SnapshotEntry
    let palette: OLPalette

    var body: some View {
        let progress = entry.state.phoneTodayProgress
        Gauge(value: Double(progress.done), in: 0...Double(max(1, progress.total))) {
            Text("Today")
        } currentValueLabel: {
            Text("\(progress.done)/\(progress.total)")
                .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.7)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(Gradient(colors: palette.ringColors))
        .widgetAccentable()
        .accessibilityLabel("Today")
        .accessibilityValue("\(progress.done) of \(progress.total) done")
    }
}

// MARK: - Inbox

/// 0.5 s: one large number in the Inbox's corner and an ink Capture
/// capsule. The number is what's waiting; Capture is the one thing to do
/// from here.
struct InboxWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let palette = OLPalette(scheme, contrast: contrast)
        let identity = palette.collection(.inbox)
        let count = entry.state.snapshot.inboxCount
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Inbox")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(identity.text)
                Spacer(minLength: 0)
                Image(systemName: "tray.fill")
                    .font(.body.weight(.medium))
                    .foregroundStyle(identity.text)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            Text("\(count)")
                .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(count == 0 ? palette.muted : palette.ink)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(entry.isPlaceholder ? "Open Openlist" : count == 0 ? "all triaged" : "to triage")
                .font(.footnote)
                .foregroundStyle(palette.muted)
            Spacer(minLength: 8)
            // A button running the open-URL intent, not a `Link`: a small
            // widget opens only its own `widgetURL`, so a link here would
            // open the Inbox, not Capture (Widgets › Adding interactivity:
            // "Ensure that a widget interaction opens your app at the right
            // location").
            Button(intent: OpenURLIntent(WidgetLink.capture(listID: nil).url)) {
                CaptureCapsule(palette: palette)
            }
            .buttonStyle(.plain)
        }
        .containerBackground(palette.card, for: .widget)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .widgetURL(WidgetLink.inbox.url)
    }
}

// MARK: - Up next

struct UpNextWidgetView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let line = WidgetNext(state: entry.state, afterWork: true)
        Group {
            if family == .accessoryInline {
                Text(line.map { "\($0.label) · \($0.time) \($0.title)" } ?? "Nothing else planned")
            } else {
                // The time in the rounded figure, the thing to read at a
                // glance, and what it is under it, whole. The Lock Screen
                // draws both in its one vibrant tone, so size and weight carry
                // the order. A name too long for two lines at these sizes
                // steps both down a size before it's cut short: the widget is
                // a few lines tall, and "Update the desi…" says nothing.
                ViewThatFits(in: .vertical) {
                    rectangular(line, time: .headline, title: .subheadline, whole: true)
                    rectangular(line, time: .subheadline, title: .footnote, whole: true)
                    rectangular(line, time: .subheadline, title: .footnote, whole: false)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .widgetURL(line?.taskID.map { WidgetLink.task($0).url } ?? WidgetLink.calendar.url)
    }

    /// The rectangular widget at one pair of sizes; `whole` asks for the
    /// title's full height (up to two lines), so `ViewThatFits` moves on
    /// rather than truncating it.
    private func rectangular(_ line: WidgetNext?, time timeStyle: Font.TextStyle, title titleStyle: Font.TextStyle,
                             whole: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if let line {
                let time = Text(line.time).font(.system(timeStyle, design: .rounded, weight: .bold).monospacedDigit())
                Text("\(time)  \(Text(line.label).font(.caption.weight(.semibold)))")
                    .widgetAccentable()
            } else {
                Text("Up next")
                    .font(.caption.weight(.semibold))
                    .widgetAccentable()
            }
            Text(line?.title ?? (entry.isPlaceholder ? "Open Openlist" : "Nothing else planned"))
                .font(.system(titleStyle, weight: .semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: whole)
                // A task's name on the Lock Screen: hidden while the
                // phone is locked if the person keeps widget data private.
                .privacySensitive()
        }
    }
}

/// What's on, or next, as a widget names it: "10:00 Draft Q3 OKRs".
private struct WidgetNext {
    var label: String
    var time: String
    var title: String
    var taskID: UUID?

    /// The block under way or next; `afterWork` looks past the work in hand
    /// to what comes after it, as the Lock Screen's line beside the Live
    /// Activity does.
    init?(state: WidgetState, afterWork: Bool = false) {
        let upNext = state.upNext
        let calendar = state.calendar
        if afterWork, upNext.isRecording || upNext.phase == .now, let later = upNext.later.first {
            let taskID = state.snapshot.agenda.first { $0.id == later.id }?.taskID
            self.init(label: "Next", time: later.time, title: later.title, taskID: taskID)
        } else if upNext.phase != .none, let start = upNext.start {
            self.init(label: upNext.phase == .next ? "Next" : upNext.phaseLabel,
                      time: WidgetFormat.clock(start, calendar: calendar), title: upNext.title, taskID: upNext.taskID)
        } else {
            return nil
        }
    }

    init(label: String, time: String, title: String, taskID: UUID?) {
        self.label = label
        self.time = time
        self.title = title
        self.taskID = taskID
    }
}

// MARK: - Pieces

/// The Inbox widget's Capture capsule: the widget's one filled action, the
/// accent under white words, as wide as the widget. Tinted Home Screens draw
/// every opaque shape in one colour, so there it's an outline, which keeps
/// the word legible inside it (Widgets › Appearances).
private struct CaptureCapsule: View {
    let palette: OLPalette
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let accented = renderingMode == .accented
        Label("Capture", systemImage: "plus")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(accented ? palette.ink : palette.onAccent)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background {
                if accented {
                    Capsule().strokeBorder(palette.ink, lineWidth: 1.5).widgetAccentable()
                } else {
                    Capsule().fill(palette.accent)
                }
            }
    }
}

struct WidgetCheckbox: View {
    let done: Bool
    let late: Bool
    let palette: OLPalette
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        ZStack {
            if done && renderingMode == .accented {
                // One tint for every shape: the filled symbol's cut-out tick
                // stays visible where a white tick on the disc would vanish.
                Image(systemName: "checkmark.circle.fill")
                    .resizable()
                    .widgetAccentable()
            } else {
                Circle().fill(done ? palette.success : .clear)
                Circle().strokeBorder(done ? palette.success : late ? palette.danger : palette.lineStrong, lineWidth: 1.6)
                if done {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: 18, height: 18)
        // 30 by 34: past the 28-point minimum target (Accessibility › Mobility).
        .frame(width: 30, height: 34)
        .contentShape(.rect)
    }
}

extension WidgetState {
    /// Done today out of all the iPhone's Today holds: overdue, due, planned
    /// and starred, "2 of 13".
    var phoneTodayProgress: (done: Int, total: Int) {
        let progress = todayProgress
        return (progress.done, progress.total + snapshot.plannedTodayCount)
    }

    /// How much of that is done, 0–1: the ring's arc.
    var phoneTodayFraction: Double {
        let progress = phoneTodayProgress
        return progress.total == 0 ? 0 : Double(progress.done) / Double(progress.total)
    }

    /// The medium widget's rows, in the order the iPhone's Today draws them:
    /// one late row to flag the backlog, the left column counting the rest,
    /// then the day's work by its time. A tap's row keeps its place.
    func phoneTodayRows(limit: Int) -> [WidgetSnapshot.Item] {
        let plan = snapshot.todayPlan.isEmpty ? snapshot.todayItems : snapshot.todayPlan
        let rows = plan.filter { !$0.isCompleted || isClosing($0) }
        let late = rows.filter { $0.isOverdue(at: now, calendar: calendar) }
        let rest = rows.filter { !$0.isOverdue(at: now, calendar: calendar) }
        let lateShown = min(late.count, max(1, limit - rest.count))
        return Array((late.prefix(lateShown) + rest).prefix(limit))
    }
}
