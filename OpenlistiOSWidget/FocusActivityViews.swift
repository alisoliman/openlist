//
//  FocusActivityViews.swift
//  OpenlistiOSWidget
//
//  The Live Activity's and Dynamic Island's views (`Widgets` artboard):
//  plain SwiftUI over `FocusActivityState`, so the Mac's render harness
//  draws the same views the iPhone does.
//

import AppIntents
import SwiftUI
import WidgetKit

/// The Live Activity's colours: the artboard draws it on a dark card in
/// either appearance, #14151A at .88 under #F4F4F6.
enum FocusInk {
    static let card = WidgetStyle.rgb(0x14151A, 0.88)
    static let text = WidgetStyle.rgb(0xF4F4F6)
    static let secondary = WidgetStyle.rgb(0xF4F4F6, 0.65)
    static let track = WidgetStyle.rgb(0xFFFFFF, 0.12)
    static let well = WidgetStyle.rgb(0xFFFFFF, 0.14)
}

/// The Lock Screen card, 364 × 96 on the artboard: the round's ring with
/// Pause in it, "Pomodoro 2 of 4" over the task, and the round's time left
/// in big light tabular figures.
struct FocusLockScreenView: View {
    let state: FocusActivityState
    let taskID: UUID?
    let occurrenceID: UUID?
    var now = Date.now

    var body: some View {
        let clock = state.clock(at: now)
        HStack(spacing: 14) {
            FocusRingButton(state: state, clock: clock, taskID: taskID, occurrenceID: occurrenceID, size: 52)
            FocusHeadline(state: state, clock: clock)
                .frame(maxWidth: .infinity, alignment: .leading)
            FocusTimer(clock: clock, size: 30)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 22)
        .foregroundStyle(FocusInk.text)
        // Words grow with the text size up to what the card holds.
        .dynamicTypeSize(...WidgetType.largest)
    }
}

/// "Pomodoro 2 of 4" in 13 at .65 over the task in 15 semibold.
struct FocusHeadline: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: FocusActivityState
    let clock: Pomodoro

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(clock.label)
                .widgetFont(13, digits: true)
                .foregroundStyle(FocusInk.secondary)
                .contentTransition(reduceMotion ? .opacity : .numericText())
            Text(state.title)
                .widgetFont(15, .semibold)
                .foregroundStyle(FocusInk.text)
                // A task's name on the Lock Screen: hidden while the phone
                // is locked if the person keeps Live Activity data private.
                .privacySensitive()
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// The round's time left, counting down on the activity's own clock, or
/// held while paused: "18:42" in light tabular figures, −.03 em.
struct FocusTimer: View {
    let clock: Pomodoro
    var size: CGFloat = 30
    var weight: Font.Weight = .light
    /// Letter-spacing in ems: the Lock Screen's −.03, none in the island.
    var tracking: CGFloat = -0.03
    /// The width the timer holds, in multiples of its type size: "25:00".
    var width: CGFloat = 2.8
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scaled = size * WidgetType.scale(typeSize)
        Group {
            if clock.isPaused || clock.end <= LiveClock.now {
                Text(Pomodoro.clock(clock.remaining(at: LiveClock.now)))
            } else {
                LiveClock.countdown(to: clock.end, from: clock.start)
            }
        }
        .widgetFont(size, weight, digits: true)
        .tracking(tracking * scaled)
        .foregroundStyle(FocusInk.text)
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
        // A timer's text takes all the width it can; this holds it.
        .frame(width: scaled * width, alignment: .trailing)
        // The time itself is what VoiceOver reads, after the headline.
        .accessibilityHint(clock.phase == .rest ? "Left of the break" : "Left of the round")
    }
}

/// The round's ring, draining from twelve as it runs, round the pause (or,
/// paused, the play) that stops and starts it in the app.
struct FocusRingButton: View {
    let state: FocusActivityState
    let clock: Pomodoro
    let taskID: UUID?
    let occurrenceID: UUID?
    var size: CGFloat = 52
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Paused, or on a break, ▶ resumes the work (a break ends early);
        // running, Pause stops it.
        let resumes = clock.isPaused || clock.phase == .rest
        let ring = FocusRing(clock: clock, size: size, lineWidth: size >= 40 ? 4 : 2)
            .overlay {
                Image(systemName: resumes ? "play.fill" : "pause")
                    .font(.system(size: size * 0.26, weight: .heavy))
                    .foregroundStyle(FocusInk.text)
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            }
        if let taskID, let occurrenceID {
            Group {
                if resumes {
                    Button(intent: ResumeWorkIntent(taskID: taskID, occurrenceID: occurrenceID)) { ring }
                        .accessibilityLabel(clock.phase == .rest ? "End the break and resume" : "Resume")
                } else {
                    Button(intent: PauseWorkIntent(taskID: taskID, occurrenceID: occurrenceID)) { ring }
                        .accessibilityLabel("Pause")
                }
            }
            .buttonStyle(.plain)
        } else {
            ring.accessibilityHidden(true)
        }
    }
}

/// What's left of the round as a ring on its faint track, from twelve
/// clockwise. Running, it drains on the activity's own clock; paused, or
/// in the render harness, it's drawn at the moment.
struct FocusRing: View {
    let clock: Pomodoro
    var size: CGFloat = 52
    var lineWidth: CGFloat = 4

    var body: some View {
        Group {
            #if WIDGET_RENDER
            still
            #else
            if clock.isPaused || clock.end <= LiveClock.now {
                still
            } else {
                ProgressView(timerInterval: clock.start...clock.end, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.circular)
                .tint(FocusInk.text)
                .labelsHidden()
            }
            #endif
        }
        .frame(width: size, height: size)
    }

    private var still: some View {
        ZStack {
            Circle().inset(by: lineWidth / 2).stroke(FocusInk.track, lineWidth: lineWidth)
            Circle()
                .inset(by: lineWidth / 2)
                .trim(from: 0, to: clock.remainingFraction(at: LiveClock.now))
                .stroke(FocusInk.text, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

// MARK: - Dynamic Island

/// Compact, leading: the round's ring at the Today ring's 18 points,
/// draining on the activity's own clock. (A pie inside a ring, as the
/// artboard draws it, can't run live: the system's timer views draw rings,
/// and an 8-point one inside the ring read as a hairline on the device.)
struct FocusCompactRing: View {
    let state: FocusActivityState
    var now = Date.now

    var body: some View {
        let clock = state.clock(at: now)
        FocusRing(clock: clock, size: 18, lineWidth: 2.5)
            .frame(width: 18, height: 18)
            .accessibilityElement()
            .accessibilityLabel(clock.label)
    }
}

/// Compact, trailing: "18:42", 14 semibold tabular, held to 44 points.
struct FocusCompactTimer: View {
    let state: FocusActivityState
    var now = Date.now

    var body: some View {
        FocusTimer(clock: state.clock(at: now), size: 14, weight: .semibold, tracking: 0, width: 44.0 / 14)
    }
}

/// Expanded: the Lock Screen card's three parts, and Done under them.
struct FocusExpandedBottom: View {
    let state: FocusActivityState
    let taskID: UUID?
    let occurrenceID: UUID?

    var body: some View {
        if let taskID, let occurrenceID {
            Button(intent: FinishWorkIntent(taskID: taskID, occurrenceID: occurrenceID)) {
                Label("Done", systemImage: "checkmark")
                    .widgetFont(15, .semibold)
                    .foregroundStyle(FocusInk.text)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(FocusInk.well))
            }
            .buttonStyle(.plain)
        }
    }
}

#if RENDER_LIVE
/// The Live Activity, the Dynamic Island's compact pill, and its expanded
/// state, drawn at the artboard's sizes.
enum FocusActivityRender {
    static var cases: [RenderCase] {
        let entry = SnapshotEntry.artboard(work: .working)
        let now = entry.date
        let pomodoro = Pomodoro.at(recorded: 25 * 60 + 6 * 60 + 18, running: true, breakSince: nil, now: now)
        let state = FocusActivityState(phase: .working, title: "Excellence proposal", listLine: "Work",
                                       endsAt: pomodoro.end, startedAt: pomodoro.start, pomodoro: pomodoro)
        let paused = FocusActivityState(phase: .paused, title: "Excellence proposal", listLine: "Work",
                                        endsAt: pomodoro.end, startedAt: pomodoro.start,
                                        pomodoro: Pomodoro.at(recorded: 25 * 60 + 6 * 60 + 18, running: false, breakSince: nil, now: now))
        let rest = FocusActivityState(phase: .paused, title: "Excellence proposal", listLine: "Work",
                                      endsAt: now.addingTimeInterval(180), startedAt: now.addingTimeInterval(-120),
                                      pomodoro: Pomodoro.at(recorded: 50 * 60, running: false, breakSince: now.addingTimeInterval(-120), now: now))
        let id = UUID()
        func card(_ name: String?, _ state: FocusActivityState) -> RenderCase {
            RenderCase("live", .systemMedium, state: name, entry: entry, size: CGSize(width: 364, height: 96)) { _, _, _ in
                FocusLockScreenView(state: state, taskID: id, occurrenceID: id, now: now)
                    .background(FocusInk.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            }
        }
        let island = RenderCase("island", .systemMedium, state: "compact", entry: entry, size: CGSize(width: 240, height: 40)) { _, _, _ in
            HStack {
                FocusCompactRing(state: state, now: now)
                Spacer()
                FocusCompactTimer(state: state, now: now)
            }
            .padding(.horizontal, 14)
            .frame(width: 240, height: 40)
            .background(Color.black, in: Capsule())
        }
        let minimal = RenderCase("island", .systemMedium, state: "minimal", entry: entry, size: CGSize(width: 40, height: 40)) { _, _, _ in
            FocusCompactRing(state: state, now: now)
                .padding(.leading, -2)
                .frame(width: 40, height: 40)
                .background(Color.black, in: Circle())
        }
        let expanded = RenderCase("island", .systemMedium, state: "expanded", entry: entry, size: CGSize(width: 371, height: 160)) { _, _, _ in
            VStack(spacing: 10) {
                HStack(spacing: 14) {
                    FocusRingButton(state: state, clock: state.clock(at: now), taskID: id, occurrenceID: id, size: 52)
                    FocusHeadline(state: state, clock: state.clock(at: now))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    FocusTimer(clock: state.clock(at: now), size: 30)
                }
                FocusExpandedBottom(state: state, taskID: id, occurrenceID: id)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(width: 371, height: 160)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 44, style: .continuous))
        }
        // The Say tasks control as Control Center draws its label: the mic,
        // then the waveform and "Listening" while the app listens.
        func control(_ listening: Bool) -> RenderCase {
            RenderCase("saytasks", .systemSmall, state: listening ? "listening" : nil, entry: entry,
                       size: CGSize(width: 76, height: 104)) { _, _, _ in
                VStack(spacing: 8) {
                    Image(systemName: listening ? "waveform" : "mic")
                        .widgetFont(26, .medium)
                        .foregroundStyle(WidgetStyle.light.ink)
                        .frame(width: 76, height: 76)
                        .background(Circle().fill(WidgetStyle.rgb(0xFFFFFF, 0.82)))
                    Text(listening ? "Listening" : "Say tasks")
                        .widgetFont(12, .medium)
                        .foregroundStyle(WidgetStyle.light.ink)
                }
            }
        }
        return [card(nil, state), card("paused", paused), card("break", rest), island, minimal, expanded, control(false), control(true)]
            + LockScreenRender.cases
    }
}
#endif
