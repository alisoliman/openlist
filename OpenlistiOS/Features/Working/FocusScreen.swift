//
//  FocusScreen.swift
//  OpenlistiOS
//

import SwiftUI

/// Focus (`PhoneFocus`): a full-screen dark page over everything, opened from
/// Up next's ▶ or a task's ▶, zooming from it. ⌄ minimises it to the Live
/// Activity (the work runs on); the task's title; the round's time left in
/// a ring that drains as it runs ("18:42", "then a 5-min break"); the four
/// rounds as dots, the one on now wider; Stop, Pause (Play once paused)
/// and Skip to break; and the step in hand, whose ring ticks it off.
///
/// The rounds are 25 minutes of focus and 5 of break, four of them, read
/// with the shared `Pomodoro` from what the work session recorded, as the
/// Live Activity, the widgets and the Mac read them: a break is a pause with
/// `Pomodoro.breakReason`. `PhoneFocus` runs them: a round's end pauses the
/// work for its break, the break's end sets it going again. Focus goes once
/// its task is done or no longer the work. Dark in both appearances.
struct FocusScreen: View {
    @Environment(PhoneEnvironment.self) private var env

    var body: some View {
        let clock = env.clock
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            FocusPage(now: clock.now)
        }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }
}

/// Focus's colours, the same in either appearance (`PhoneFocus`).
private enum FocusInk {
    static let text = Color(red: 0xF4 / 255, green: 0xF4 / 255, blue: 0xF6 / 255)
    static let well = Color.white.opacity(0.08)
    static let card = Color.white.opacity(0.07)
    static let track = Color.white.opacity(0.08)
    static let dotOff = Color.white.opacity(0.18)
    static let glyphOnText = Color(red: 0x0E / 255, green: 0x0F / 255, blue: 0x12 / 255)
}

private struct FocusPage: View {
    let now: Date
    @Environment(PhoneEnvironment.self) private var env
    @Environment(\.phoneLibrary) private var library
    @Environment(\.olStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize: CGFloat = 72
    /// The task was just ticked off here: Focus goes once the tick lands.
    @State private var finishing = false

    var body: some View {
        let work = PhoneWork(env: env, now: now)
        let focus = env.focus
        VStack(spacing: 0) {
            HStack {
                circleButton("chevron.down", label: "Minimise", size: 44, glyph: 17) { env.navigator.dismissCover() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("working.close")
                Spacer()
            }
            if let task = work.task, work.state != .planned {
                session(task, work: work)
            } else if let task = work.task {
                planned(task)
            } else {
                Spacer()
                Text("Nothing in focus")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(FocusInk.text)
                Text("Start a task from Up next or its page.")
                    .font(.subheadline)
                    .foregroundStyle(FocusInk.text.opacity(0.6))
                    .padding(.top, 6)
                Spacer()
            }
        }
        .padding(.horizontal, OLMetrics.gutter)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .modifier(ScreenRoot())
        // Work on a task here is Focus's: its rounds and breaks run from now on.
        .onChange(of: work.state == .planned ? nil : work.task?.id, initial: true) { _, id in
            if let id { focus.open(id) }
        }
        // Its task done, switched or stopped elsewhere: Focus goes.
        .onChange(of: focus.taskID) { old, new in
            if old != nil, new == nil, !finishing { env.navigator.dismissCover() }
        }
    }

    // MARK: The session

    /// The work's pomodoro, read as the widgets and the Mac read it.
    private func pomodoro(_ task: Block, work: PhoneWork) -> Pomodoro {
        if let reading = env.focus.pomodoro(for: task.id, at: now) { return reading }
        let breakSince = work.state == .paused ? PhoneLiveActivity.breakStart(of: task, store: env.store) : nil
        return Pomodoro.at(recorded: work.workedMinutes * 60, running: work.state == .working, breakSince: breakSince, now: now)
    }

    @ViewBuilder private func session(_ task: Block, work: PhoneWork) -> some View {
        let round = pomodoro(task, work: work)
        let resting = round.phase == .rest
        let running = work.state == .working
        let compact = dynamicTypeSize.isAccessibilitySize
        ScrollView {
            VStack(spacing: 0) {
                // The task's page opens over Focus, and Back comes back here.
                Button { env.navigator.open(.taskDetail(task.id)) } label: {
                    Text(task.displayTitle)
                        .font(.subheadline)
                        .foregroundStyle(FocusInk.text.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(OLPressStyle())
                .padding(.top, 24)
                .accessibilityHint("Opens the task")
                .accessibilityIdentifier("focus.task")
                ring(round, resting: resting)
                    .frame(width: compact ? 300 : 280, height: compact ? 300 : 280)
                    .padding(.top, 34)
                dots(round)
                    .padding(.top, 22)
                controls(task, round: round, running: running, resting: resting)
                    .padding(.top, 30)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        stepCard(task)
            .padding(.top, 10)
    }

    /// The round's ring, draining as it runs (or the break's), its time
    /// left in light tabular figures, rolling, and what comes after it.
    private func ring(_ round: Pomodoro, resting: Bool) -> some View {
        let left = round.remaining(at: now)
        let fraction = round.remainingFraction(at: now)
        let after = resting ? "then round \(min(Pomodoro.rounds, round.round + 1)) of \(Pomodoro.rounds)"
            : round.round >= Pomodoro.rounds ? "the last round" : "then a 5-min break"
        return ZStack {
            Circle()
                .stroke(FocusInk.track, lineWidth: 6)
                .padding(6)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(FocusInk.text, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(6)
                // Linear over each second, so it drains without steps; in a
                // step a second with Reduce Motion.
                .animation(round.isPaused || style.reduceMotion ? nil : .linear(duration: 1), value: fraction)
            VStack(spacing: 2) {
                Text(Pomodoro.clock(left))
                    .font(.system(size: min(timerSize, 96), weight: .light).monospacedDigit())
                    .tracking(-2.8)
                    .foregroundStyle(FocusInk.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(style.reduceMotion ? .identity : .numericText(countsDown: true))
                    .animation(style.fading(OLStyle.snappy), value: Int(left.rounded(.up)))
                Text(resting ? "Break · \(after)" : round.isPaused ? "Paused · \(after)" : after)
                    .font(OLFont.meta)
                    .foregroundStyle(FocusInk.text.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
            }
            .padding(.horizontal, 28)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("focus.timer")
        .accessibilityLabel(resting ? "Break" : round.isPaused ? "Paused" : "Focus")
        .accessibilityValue("\(Pomodoro.clock(left)) left, \(after)")
    }

    /// The four rounds: done ones filled, the one on now a wider pill that
    /// fills in as it starts.
    private func dots(_ round: Pomodoro) -> some View {
        HStack(spacing: 6) {
            ForEach(1...Pomodoro.rounds, id: \.self) { index in
                let current = index == round.round && round.phase == .focus
                let done = index < round.round || (index == round.round && round.phase == .rest)
                Capsule()
                    .fill(done || current ? FocusInk.text : FocusInk.dotOff)
                    .frame(width: current ? 18 : 8, height: 8)
            }
        }
        .animation(style.fading(OLStyle.snappy), value: "\(round.round)\(round.phase)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(round.label)
        .accessibilityIdentifier("focus.rounds")
    }

    /// Stop, Pause or Play (the two replace each other), and Skip to
    /// break, which on a break is Skip break.
    private func controls(_ task: Block, round: Pomodoro, running: Bool, resting: Bool) -> some View {
        HStack(spacing: 22) {
            circleButton("stop", label: "End session", size: 56, glyph: 20) { stop(task) }
                .accessibilityIdentifier("working.stop")
            Button { togglePause(task, running: running) } label: {
                Image(systemName: running ? "pause.fill" : "play.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(FocusInk.glyphOnText)
                    .contentTransition(style.reduceMotion ? .identity : .symbolEffect(.replace))
                    .animation(style.fading(OLStyle.snappy), value: running)
                    .frame(width: 84, height: 84)
                    .background(FocusInk.text, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(OLPressStyle())
            .accessibilityLabel(running ? "Pause" : "Resume")
            .accessibilityIdentifier("working.pause")
            circleButton("forward.end", label: resting ? "Skip break" : "Skip to break", size: 56, glyph: 20) {
                if resting { env.actions.startWork(task) } else { skipToBreak() }
                env.focus.sync()
            }
            .disabled(!resting && (!running || round.round >= Pomodoro.rounds && round.remaining(at: now) <= 0))
            .accessibilityIdentifier("focus.skip")
        }
        .olHaptic(.selection, trigger: running)
    }

    /// The step in hand, "Outline the three pillars · Step 4 of 5", whose
    /// ring ticks it off; with no steps left, the task itself.
    private func stepCard(_ task: Block) -> some View {
        let steps = library.subtasks(of: task).sorted { $0.sortIndex < $1.sortIndex }
        let open = steps.firstIndex { !$0.isCompleted && !env.actions.isClosing($0.id) }
        let item = open.map { steps[$0] } ?? task
        let closing = env.actions.isClosing(item.id)
        return HStack(spacing: 12) {
            OLCheckbox(closing || item.isCompleted ? .done : .open, size: 20, title: item.displayTitle) {
                // The task itself ticked off (a repeating one moves on to its
                // next day rather than closing): Focus goes once the tick lands.
                let finishes = open == nil && !closing && !task.isCompleted
                if finishes { finishing = true }
                env.actions.toggle(item)
                guard finishes else { return }
                let focus = env.focus, navigator = env.navigator
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(style.reduceMotion ? 250 : 650))
                    focus.close()
                    navigator.dismissCover()
                }
            }
            .accessibilityIdentifier(open == nil ? "working.done" : "focus.step")
            Text(item.displayTitle)
                .font(.subheadline)
                .foregroundStyle(FocusInk.text)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(item.id)
                .transition(.opacity)
            if let open {
                Text("Step \(open + 1) of \(steps.count)")
                    .contentTransition(style.reduceMotion ? .identity : .numericText(value: Double(open)))
                    .font(OLFont.meta.monospacedDigit())
                    .foregroundStyle(FocusInk.text.opacity(0.6))
            }
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 56)
        .background(FocusInk.card, in: .capsule)
        .animation(style.fading(OLStyle.snappy), value: item.id)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(open == nil ? "The task" : "The step in hand")
    }

    // MARK: Not started

    /// A slot on now that hasn't started: Start.
    private func planned(_ task: Block) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Text(task.displayTitle)
                .font(.title3.weight(.semibold))
                .foregroundStyle(FocusInk.text)
                .multilineTextAlignment(.center)
            Button { env.actions.startWork(task) } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(FocusInk.glyphOnText)
                    .frame(width: 84, height: 84)
                    .background(FocusInk.text, in: .circle)
            }
            .buttonStyle(OLPressStyle())
            .accessibilityLabel("Start focus")
            .accessibilityIdentifier("working.pause")
            Spacer()
        }
    }

    // MARK: Parts

    private func circleButton(_ symbol: String, label: String, size: CGFloat, glyph: CGFloat,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: glyph, weight: .semibold))
                .foregroundStyle(FocusInk.text)
                .frame(width: size, height: size)
                .background(FocusInk.well, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(OLPressStyle())
        .accessibilityLabel(label)
    }

    // MARK: Controls

    private func togglePause(_ task: Block, running: Bool) {
        if running {
            env.calendar.pause(now: env.now)
        } else {
            env.actions.startWork(task)
        }
        env.focus.sync()
    }

    /// The round's break now: the work pauses with `Pomodoro.breakReason`,
    /// which the page, the Live Activity and the widgets read as the break.
    private func skipToBreak() {
        env.calendar.pause(reason: Pomodoro.breakReason, now: env.now)
    }

    /// Stops recording and lets the work go: what ran is kept. Undo picks
    /// it up again.
    private func stop(_ task: Block) {
        let minutes = Int(env.calendar.trackedMinutes(for: task, now: env.now).rounded())
        env.focus.close()
        env.calendar.stopWorking(now: env.now)
        env.calendar.dismissResume()
        let env = env
        env.tray.show("Stopped · \(minutes) min recorded", icon: "stop.circle", tone: .neutral, seconds: 5) {
            env.calendar.restoreResume(WorkTaskReference(task))
            if env.actions.startWork(task) { env.navigator.show(.working) }
        }
        env.haptics.play(.soft)
        env.navigator.dismissCover()
    }
}

/// The page's identifier for the tests and VoiceOver, and Esc to minimise.
private struct ScreenRoot: ViewModifier {
    @Environment(PhoneEnvironment.self) private var env

    func body(content: Content) -> some View {
        content
            .accessibilityIdentifier(PhoneRoute.working.screenIdentifier)
            .accessibilityAction(.escape) { env.navigator.dismissCover() }
    }
}
