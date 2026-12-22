//
//  FocusActivityViews.swift
//  OpenlistiOSWidget
//
//  Focus's Live Activity on the Lock Screen (`PhoneLive`) and in the Dynamic
//  Island (`PhoneIsland`): plain SwiftUI over `FocusActivityState`, so the
//  Mac's render harness draws the same views the iPhone does.
//

import AppIntents
import SwiftUI
import WidgetKit

/// The Live Activity's colours. On the Lock Screen (`PhoneLive`) the card
/// is a light platter under ink type with an ink Done; in dark it takes the
/// island's colours. iOS 27 draws the card on its glass, which lets the
/// wallpaper through, so the card fills itself at .9 over it: the light
/// card reads as the artboard's rgba(245,245,247,.82), and its #63656B
/// secondary measured 4.8:1 on it over a dark wallpaper.
/// The Dynamic Island is always dark: #F4F4F6 type and ring, #A1A3AA
/// secondary, Pause on a white .14 well and a #F4F4F6 Done.
nonisolated struct FocusPalette: Sendable {
    let card: Color
    let text: Color
    let secondary: Color
    /// A round still to come.
    let dotOff: Color
    /// Pause's (Resume's) well.
    let well: Color
    /// Done's fill, and its glyph and word.
    let primary: Color
    let onPrimary: Color
    /// What the card paints under its content, over the system's glass.
    var fill: Color = .clear

    static let light = FocusPalette(card: WidgetStyle.rgb(0xF5F5F7, 0.82), text: WidgetStyle.rgb(0x111214),
                                    secondary: WidgetStyle.rgb(0x63656B), dotOff: WidgetStyle.rgb(0x111214, 0.2),
                                    well: WidgetStyle.rgb(0x111214, 0.07), primary: WidgetStyle.rgb(0x111214),
                                    onPrimary: .white, fill: WidgetStyle.rgb(0xF5F5F7, 0.9))
    static let dark = FocusPalette(card: WidgetStyle.rgb(0x14151A, 0.82), text: WidgetStyle.rgb(0xF4F4F6),
                                   secondary: WidgetStyle.rgb(0xA1A3AA), dotOff: WidgetStyle.rgb(0xF4F4F6, 0.25),
                                   well: WidgetStyle.rgb(0xFFFFFF, 0.14), primary: WidgetStyle.rgb(0xF4F4F6),
                                   onPrimary: .black, fill: WidgetStyle.rgb(0x14151A, 0.9))

}

/// The Lock Screen card (`PhoneLive`): the Today ring, "Focus" with the
/// four rounds as dots over the task, the round's time left, and Pause
/// (Resume once paused or on a break) beside an ink Done.
struct FocusLockScreenView: View {
    let state: FocusActivityState
    let taskID: UUID?
    let occurrenceID: UUID?
    /// Light or dark as the app says (`WorkLiveActivity`), which the Lock
    /// Screen's own colour scheme doesn't.
    let palette: FocusPalette
    var now = Date.now

    var body: some View {
        let clock = state.clock(at: now)
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                FocusTodayRing(state: state, size: 44, lineWidth: 2.6, color: palette.text)
                VStack(alignment: .leading, spacing: 2) {
                    FocusRounds(clock: clock, palette: palette)
                    FocusTitle(title: state.title, size: 16, color: palette.text)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                FocusTimer(clock: clock, size: 30, tracking: -0.01, color: palette.text)
            }
            FocusButtons(clock: clock, taskID: taskID, occurrenceID: occurrenceID, palette: palette)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(palette.fill)
        // Words grow with the text size up to what the card holds.
        .dynamicTypeSize(...WidgetType.largest)
    }
}

/// The Today ring at the head of the card and the island: the ring the
/// dock's Today tab and the app icon wear, filled as far as Today's tasks
/// are done.
struct FocusTodayRing: View {
    let state: FocusActivityState
    var size: CGFloat
    var lineWidth: CGFloat
    var color: Color

    var body: some View {
        DayRing(fraction: state.todayFraction ?? 0, size: size, color: color, lineWidth: lineWidth)
    }
}

/// "Focus ● ● ○ ○": the phase in 13 secondary, then the four rounds as
/// 6-point dots, filled up to the one on now. Paused it says "Paused", on a
/// break "Break".
struct FocusRounds: View {
    let clock: Pomodoro
    let palette: FocusPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            Text(clock.phaseName)
                .widgetFont(13)
                .foregroundStyle(palette.secondary)
                .contentTransition(.opacity)
            ForEach(1...Pomodoro.rounds, id: \.self) { index in
                let current = index == clock.round && clock.phase == .focus
                Capsule()
                    .fill(index <= clock.roundsReached ? palette.text : palette.dotOff)
                    .frame(width: current ? 13 : 6, height: 6)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.82)
        .animation(reduceMotion ? nil : .snappy, value: "\(clock.round)\(clock.phase)\(clock.isPaused)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(clock.label)
    }
}

/// The task, one line, semibold: hidden on a locked phone when Live
/// Activity data is kept private.
struct FocusTitle: View {
    let title: String
    var size: CGFloat
    var color: Color

    var body: some View {
        Text(title)
            .widgetFont(size, .semibold)
            .foregroundStyle(color)
            .lineLimit(1)
            .privacySensitive()
    }
}

/// The round's time left, counting down on the activity's own clock, or
/// held while paused: "18:42" in semibold tabular figures.
struct FocusTimer: View {
    let clock: Pomodoro
    var size: CGFloat = 30
    /// Letter-spacing in ems: the Lock Screen's −.01, none in the island.
    var tracking: CGFloat = 0
    var color: Color
    /// The width the timer holds, in multiples of its type size: "25:00".
    var width: CGFloat = 2.9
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
        .widgetFont(size, .semibold, digits: true)
        .tracking(tracking * scaled)
        .foregroundStyle(color)
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
        // A timer's text takes all the width it can; this holds it.
        .frame(width: scaled * width, alignment: .trailing)
        // The time itself is what VoiceOver reads, after the rounds.
        .accessibilityHint(clock.phase == .rest ? "Left of the break" : "Left of the round")
    }
}

/// Pause and Done, two capsules side by side: Pause (two bars) on a quiet
/// well, swapping to Resume (play) once paused or on a break, where it ends
/// the break early; Done (a tick) filled. Both run the app's own intents.
struct FocusButtons: View {
    let clock: Pomodoro
    let taskID: UUID?
    let occurrenceID: UUID?
    let palette: FocusPalette
    /// The Lock Screen's 40-point capsules in 15; the island's are 38 in 14.
    var height: CGFloat = 40
    var size: CGFloat = 15
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Paused, or on a break, ▶ resumes the work (a break ends early);
        // running, Pause stops it.
        let resumes = clock.isPaused || clock.phase == .rest
        HStack(spacing: 8) {
            if let taskID, let occurrenceID {
                // One button whose intent changes, so its glyph and word
                // replace each other rather than one button another.
                let intent: any AppIntent = resumes ? ResumeWorkIntent(taskID: taskID, occurrenceID: occurrenceID)
                    : PauseWorkIntent(taskID: taskID, occurrenceID: occurrenceID)
                Button(intent: intent) { pause(resumes) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(resumes ? clock.phase == .rest ? "End the break and resume" : "Resume" : "Pause")
                Button(intent: FinishWorkIntent(taskID: taskID, occurrenceID: occurrenceID)) { done }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Done")
            } else {
                pause(resumes)
                done
            }
        }
    }

    private func pause(_ resumes: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: resumes ? "play.fill" : "pause")
                .font(.system(size: size - 2, weight: resumes ? .regular : .medium))
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            Text(resumes ? "Resume" : "Pause")
                .widgetFont(size, .medium)
                .contentTransition(.opacity)
        }
        .foregroundStyle(palette.text)
        .lineLimit(1)
        .frame(maxWidth: .infinity, minHeight: height)
        .background(Capsule().fill(palette.well))
        .contentShape(Capsule())
    }

    private var done: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark")
                .font(.system(size: size - 2, weight: .semibold))
            Text("Done")
                .widgetFont(size, .semibold)
        }
        .foregroundStyle(palette.onPrimary)
        .lineLimit(1)
        .frame(maxWidth: .infinity, minHeight: height)
        .background(Capsule().fill(palette.primary))
        .contentShape(Capsule())
    }
}

// MARK: - Dynamic Island

/// Expanded, the head of the card (`PhoneIsland`): "Focus · round 2 of 4"
/// in 12 over the task in 15 semibold.
struct FocusIslandHeadline: View {
    let state: FocusActivityState
    let clock: Pomodoro
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(clock.label)
                .widgetFont(12, digits: true)
                .foregroundStyle(FocusPalette.dark.secondary)
                .contentTransition(reduceMotion ? .opacity : .numericText())
            FocusTitle(title: state.title, size: 15, color: FocusPalette.dark.text)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// Expanded (`PhoneIsland`): the ring, the headline and the timer in a row
/// over Pause and Done, the whole card under the camera, so the task sits
/// beside its ring as the artboard draws it.
struct FocusIslandCard: View {
    let state: FocusActivityState
    let clock: Pomodoro
    let taskID: UUID?
    let occurrenceID: UUID?

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                FocusTodayRing(state: state, size: 36, lineWidth: 2.4, color: FocusPalette.dark.text)
                FocusIslandHeadline(state: state, clock: clock)
                    .frame(maxWidth: .infinity, alignment: .leading)
                FocusTimer(clock: clock, size: 28, color: FocusPalette.dark.text)
            }
            FocusButtons(clock: clock, taskID: taskID, occurrenceID: occurrenceID, palette: .dark, height: 38, size: 14)
        }
        .padding(.horizontal, 6)
    }
}

/// Compact, leading, and minimal: the Today ring at 18 points (r 7, a
/// 2-point ring round a pie of r 4). Alone in the minimal island, it's what
/// VoiceOver reads of Focus: "Focus · round 2 of 4", "Paused …", "Break …".
struct FocusCompactRing: View {
    let state: FocusActivityState
    var now = Date.now

    var body: some View {
        FocusTodayRing(state: state, size: 18, lineWidth: 2, color: FocusPalette.dark.text)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(state.clock(at: now).label)
    }
}

/// Compact, trailing: "18:42", 14 semibold tabular, held to 42 points.
struct FocusCompactTimer: View {
    let state: FocusActivityState
    var now = Date.now

    var body: some View {
        FocusTimer(clock: state.clock(at: now), size: 14, color: FocusPalette.dark.text, width: 3)
    }
}

#if RENDER_LIVE
/// The Lock Screen card on `PhoneLive`'s wallpaper, running, paused and on
/// a break; the Dynamic Island's compact pill, minimal and expanded
/// presentations, drawn at the artboards' sizes.
enum FocusActivityRender {
    static var cases: [RenderCase] {
        let entry = SnapshotEntry.artboard(work: .working)
        let now = entry.date
        let recorded: TimeInterval = 25 * 60 + 6 * 60 + 18
        let title = "Draft the proposal"
        let pomodoro = Pomodoro.at(recorded: recorded, running: true, breakSince: nil, now: now)
        let state = FocusActivityState(phase: .working, title: title, endsAt: pomodoro.end,
                                       startedAt: pomodoro.start, pomodoro: pomodoro, todayFraction: 0.62)
        let held = Pomodoro.at(recorded: recorded, running: false, breakSince: nil, now: now)
        let paused = FocusActivityState(phase: .paused, title: title, endsAt: held.end,
                                        startedAt: held.start, pomodoro: held, todayFraction: 0.62)
        let resting = Pomodoro.at(recorded: 50 * 60, running: false, breakSince: now.addingTimeInterval(-120), now: now)
        let rest = FocusActivityState(phase: .paused, title: title, endsAt: resting.end,
                                      startedAt: resting.start, pomodoro: resting, todayFraction: 0.62)
        let id = UUID()
        // The strip of the artboard's wallpaper (#2B2E3A → #5A5262 → #B99A86
        // down the screen) the card sits on, two thirds of the way down.
        let wallpaper = LinearGradient(colors: [WidgetStyle.rgb(0x77686D), WidgetStyle.rgb(0xA3897E)], startPoint: .top,
                                       endPoint: .bottom)
        func card(_ name: String?, _ state: FocusActivityState) -> RenderCase {
            RenderCase("live", .systemMedium, state: name, entry: entry, size: CGSize(width: 390, height: 158)) { _, _, _ in
                LockCard(state: state, id: id, now: now)
                    .padding(14)
                    .frame(width: 390, height: 158)
                    .background(wallpaper)
            }
        }
        let island = RenderCase("island", .systemMedium, state: "compact", entry: entry, size: CGSize(width: 176, height: 37)) { _, _, _ in
            HStack(spacing: 10) {
                FocusCompactRing(state: state)
                Spacer(minLength: 70)
                FocusCompactTimer(state: state, now: now)
            }
            .padding(.horizontal, 14)
            .frame(width: 176, height: 37)
            .background(Color.black, in: Capsule())
        }
        let minimal = RenderCase("island", .systemMedium, state: "minimal", entry: entry, size: CGSize(width: 37, height: 37)) { _, _, _ in
            FocusCompactRing(state: state)
                .frame(width: 37, height: 37)
                .background(Color.black, in: Circle())
        }
        func expanded(_ name: String, _ state: FocusActivityState) -> RenderCase {
            RenderCase("island", .systemMedium, state: name, entry: entry, size: CGSize(width: 366, height: 124)) { _, _, _ in
                FocusIslandCard(state: state, clock: state.clock(at: now), taskID: id, occurrenceID: id)
                .padding(.horizontal, 16)
                .padding(.vertical, 18)
                .frame(width: 366, height: 124)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 44, style: .continuous))
                .environment(\.colorScheme, .dark)
            }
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
        return [card(nil, state), card("paused", paused), card("break", rest), island, minimal,
                expanded("expanded", state), expanded("expanded-paused", paused), expanded("expanded-break", rest),
                control(false), control(true)]
            + LockScreenRender.cases
    }

    /// The card, which paints its own fill, in the appearance the render's
    /// mode sets, clipped as the system's platter clips it.
    private struct LockCard: View {
        let state: FocusActivityState
        let id: UUID
        let now: Date
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            FocusLockScreenView(state: state, taskID: id, occurrenceID: id, palette: scheme == .dark ? .dark : .light, now: now)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }
}
#endif
