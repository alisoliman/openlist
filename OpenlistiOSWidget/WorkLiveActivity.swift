//
//  WorkLiveActivity.swift
//  OpenlistiOSWidget
//

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Work under way on the Lock Screen and in the Dynamic Island (mockup 05),
/// on the palette's dark ground in either appearance: the work's progress as
/// the brand's gradient ring round a stopwatch, Working or Paused, the task,
/// the minutes left counting down on their own in the rounded timer
/// figure, and Pause or Resume and Done, which act in the app.
///
/// 0.5 s: a ring closing round a stopwatch, and the minutes left in big
/// rounded digits.
struct WorkLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkActivityAttributes.self) { context in
            WorkLockScreen(context: context)
        } dynamicIsland: { context in
            let palette = OLPalette.dark
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WorkRing(state: context.state, palette: palette, size: 46)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    MinutesLeft(state: context.state, palette: palette, size: 30).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    WorkHeadline(state: context.state, palette: palette)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    WorkButtons(context: context, palette: palette)
                        .padding(.horizontal, 4)
                        .padding(.top, 6)
                }
            } compactLeading: {
                CompactLeading(state: context.state, palette: palette)
            } compactTrailing: {
                CompactTrailing(state: context.state, palette: palette)
            } minimal: {
                WorkProgressRing(state: context.state, palette: palette)
            }
            .widgetURL(WidgetLink.working.url)
            .keylineTint(palette.star)
        }
    }
}

/// The Lock Screen presentation, on the palette's dark ground: the ring and
/// what's being worked on, the minutes left, then the two buttons. It takes
/// the view's contrast, so Increase Contrast reaches it too.
private struct WorkLockScreen: View {
    let context: ActivityViewContext<WorkActivityAttributes>
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let palette = OLPalette(.dark, contrast: contrast)
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                WorkRing(state: context.state, palette: palette, size: 52)
                WorkHeadline(state: context.state, palette: palette)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MinutesLeft(state: context.state, palette: palette, size: 34)
            }
            WorkButtons(context: context, palette: palette)
        }
        .padding(16)
        .activityBackgroundTint(palette.ground)
        .activitySystemActionForegroundColor(palette.ink)
        .widgetURL(WidgetLink.working.url)
    }
}

/// The work's progress round its stopwatch: the brand's gradient ring,
/// filling on the activity's own clock while the work runs, and holding
/// still round a pause symbol while it's paused.
private struct WorkRing: View {
    let state: WorkActivityAttributes.ContentState
    let palette: OLPalette
    let size: CGFloat

    var body: some View {
        let lineWidth = (size / 9).rounded()
        ZStack {
            if state.isPaused || state.endsAt <= .now || state.startedAt >= state.endsAt {
                // Still: drawn once, at how far it got, on its track.
                Circle().stroke(palette.sunken, lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: state.progress(at: .now))
                    .stroke(state.isPaused ? AnyShapeStyle(palette.lineStrong) : AnyShapeStyle(gradient),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            } else {
                // Live: the system's ring, track and arc, runs on the
                // activity's clock; the gradient shows through it.
                gradient
                    .mask {
                        ProgressView(timerInterval: state.startedAt...state.endsAt, countsDown: false) {
                            EmptyView()
                        } currentValueLabel: {
                            EmptyView()
                        }
                        .progressViewStyle(.circular)
                        .tint(.white)
                    }
            }
            Image(systemName: state.isPaused ? "pause.fill" : "stopwatch")
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(state.isPaused ? palette.muted : palette.accentText)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var gradient: AngularGradient {
        AngularGradient(colors: palette.ringColors + [palette.ringColors[0]], center: .center,
                        startAngle: .degrees(-90), endAngle: .degrees(270))
    }
}

private struct WorkHeadline: View {
    let state: WorkActivityAttributes.ContentState
    let palette: OLPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Said in words as well as colour: Working or Paused.
            HStack(spacing: 6) {
                Circle().fill(state.isPaused ? palette.muted : palette.success).frame(width: 7, height: 7)
                Text(state.isPaused ? "Paused" : "Working")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(state.isPaused ? palette.muted : palette.successText)
            Text(state.title)
                .font(.headline)
                .foregroundStyle(palette.ink)
                .lineLimit(1)
            if !state.listLine.isEmpty {
                Text(state.listLine)
                    .font(.caption)
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// "49:58 / left", counting down on the activity's own clock while it
/// runs; "50 / min left", still, while paused.
private struct MinutesLeft: View {
    let state: WorkActivityAttributes.ContentState
    let palette: OLPalette
    let size: CGFloat

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Group {
                if let paused = state.pausedMinutesLeft {
                    Text("\(paused)")
                } else if state.endsAt > .now {
                    // Counting down on the activity's own clock.
                    Text(timerInterval: Date.now...state.endsAt, countsDown: true, showsHours: false)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                } else {
                    Text("0")
                }
            }
            // The hero timer figure: SF Rounded, tabular, as Working's.
            .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
            .tracking(-0.5)
            .foregroundStyle(palette.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Text(state.pausedMinutesLeft == nil && state.endsAt > .now ? "left" : "min left")
                .font(.caption.weight(.semibold).smallCaps())
                .foregroundStyle(palette.muted)
        }
        .frame(minWidth: 64, alignment: .trailing)
    }
}

/// The compact island's leading side: the stopwatch beside the minutes, or,
/// where the island is narrow (an iPhone in landscape), the progress ring
/// alone, as the HIG asks: "adapt your compact and minimal presentations to
/// fit inside a 28pt-diameter circle… adopt a leading view only and leave the
/// trailing view empty" (Live Activities › Creating Live Activity layouts).
private struct CompactLeading: View {
    let state: WorkActivityAttributes.ContentState
    let palette: OLPalette
    @Environment(\.isDynamicIslandLimitedInWidth) private var isLimitedInWidth

    var body: some View {
        if isLimitedInWidth {
            WorkProgressRing(state: state, palette: palette)
        } else {
            Image(systemName: "stopwatch")
                .foregroundStyle(palette.accentText)
                .accessibilityLabel(state.isPaused ? "Paused" : "Working")
        }
    }
}

private struct CompactTrailing: View {
    let state: WorkActivityAttributes.ContentState
    let palette: OLPalette
    @Environment(\.isDynamicIslandLimitedInWidth) private var isLimitedInWidth

    var body: some View {
        if !isLimitedInWidth {
            CompactMinutes(state: state)
                .foregroundStyle(state.isPaused ? palette.muted : palette.accentText)
        }
    }
}

/// The session's progress as a ring inside 28 points, for the minimal and
/// narrow compact islands: live, where the stopwatch alone said nothing new
/// (Live Activities › Minimal presentation: "display updated information
/// rather than just a logo"). Paused, it holds still with the pause symbol.
private struct WorkProgressRing: View {
    let state: WorkActivityAttributes.ContentState
    let palette: OLPalette

    var body: some View {
        Group {
            if state.isPaused || state.endsAt <= .now || state.startedAt >= state.endsAt {
                ProgressView(value: state.progress(at: .now)) {
                    Image(systemName: state.isPaused ? "pause.fill" : "stopwatch")
                }
            } else {
                ProgressView(timerInterval: state.startedAt...state.endsAt, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    Image(systemName: "stopwatch")
                }
            }
        }
        .progressViewStyle(.circular)
        .tint(palette.star)
        .foregroundStyle(palette.accentText)
        .frame(maxWidth: 28, maxHeight: 28)
        // The state, not the Pause action the symbol could be read as.
        .accessibilityLabel(state.isPaused ? "Paused" : "Working")
    }
}

private struct CompactMinutes: View {
    let state: WorkActivityAttributes.ContentState

    var body: some View {
        if let paused = state.pausedMinutesLeft {
            Text("\(paused)m")
        } else {
            Text(timerInterval: Date.now...max(Date.now, state.endsAt), countsDown: true, showsHours: false)
                .monospacedDigit()
                .frame(maxWidth: 44)
        }
    }
}

private struct WorkButtons: View {
    let context: ActivityViewContext<WorkActivityAttributes>
    let palette: OLPalette

    var body: some View {
        let taskID = UUID(uuidString: context.attributes.taskID) ?? UUID()
        let occurrenceID = UUID(uuidString: context.attributes.occurrenceID) ?? UUID()
        // 12 points apart, so a thumb on Pause doesn't land on Done
        // (Accessibility › Mobility: "about 12 points of padding around
        // elements that include a bezel").
        HStack(spacing: 12) {
            if context.state.isPaused {
                Button(intent: ResumeWorkIntent(taskID: taskID, occurrenceID: occurrenceID)) {
                    Label("Resume", systemImage: "play.fill")
                }
                .buttonStyle(WorkButtonStyle(fill: palette.sunken, ink: palette.ink))
            } else {
                Button(intent: PauseWorkIntent(taskID: taskID, occurrenceID: occurrenceID)) {
                    Label("Pause", systemImage: "pause.fill")
                }
                .buttonStyle(WorkButtonStyle(fill: palette.sunken, ink: palette.ink))
            }
            // The one filled primary: Done in the success green, its words
            // the green darkened (5.5:1, 11:1 with Increase Contrast).
            Button(intent: FinishWorkIntent(taskID: taskID, occurrenceID: occurrenceID)) {
                Label("Done", systemImage: "checkmark")
            }
            .buttonStyle(WorkButtonStyle(fill: palette.successText, ink: palette.color(OL.Pair.onSuccess)))
        }
    }
}

/// The Live Activity's buttons (mockup 05): 40 pt capsules sharing the row,
/// filled with the tint, in the callout's semibold.
private struct WorkButtonStyle: ButtonStyle {
    let fill: Color
    let ink: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(fill, in: .capsule)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
