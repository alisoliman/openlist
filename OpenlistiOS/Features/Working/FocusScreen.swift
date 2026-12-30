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
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize: CGFloat = 72
    /// Completing work stops the clock immediately. Keep the current card
    /// in place long enough to show the tick, even on the last step.
    private struct Tick {
        let id: UUID
        let work: PhoneWork
        let finishes: Bool
    }
    @State private var tick: Tick?

    var body: some View {
        let finishing = tick?.finishes == true
        let work = tick?.work ?? PhoneWork(env: env, now: now)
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
                    .allowsHitTesting(!finishing)
                    .accessibilityHidden(finishing)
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
            if old != nil, new == nil, !finishing, env.navigator.cover == .working { env.navigator.dismissCover() }
        }
        .task(id: tick?.id) {
            guard let tick else { return }
            // The two keyframes in OLCheckmark last half a second. A
            // reduced-motion check only needs its fade.
            try? await Task.sleep(for: .milliseconds(style.reduceMotion ? 180 : 500))
            guard !Task.isCancelled else { return }
            guard tick.finishes else { self.tick = nil; return }
            // Minimising or starting other work while this check lands
            // must never dismiss a new cover or stop its clock.
            guard env.navigator.cover == .working, env.navigator.coverPath.isEmpty else { return }
            if env.calendar.activeSession != nil || env.calendar.resumableTask != nil {
                self.tick = nil
                return
            }
            if focus.taskID == tick.id { focus.close() }
            env.navigator.dismissCover()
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
        let large = dynamicTypeSize.isAccessibilitySize
        // Keep pause in reach while a long title or timer scrolls. In
        // landscape the controls scroll too, leaving room for the timer.
        let pinControls = large && verticalSizeClass != .compact
        let buttons = controls(task, round: round, running: running, resting: resting)
        GeometryReader { viewport in
            // A tall step card or a small display leaves less room above
            // Pause. Put the ring beside the time when it won't fit around it.
            let compactClock = large && viewport.size.height < 480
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
                    .padding(.top, large ? 8 : 24)
                    .accessibilityHint("Opens the task")
                    .accessibilityIdentifier("focus.task")
                    ring(round, resting: resting, compact: compactClock)
                        .frame(maxWidth: compactClock ? .infinity : 280)
                        .padding(.top, large ? 12 : 24)
                    dots(round)
                        .padding(.top, large ? 12 : 22)
                    if !pinControls { buttons.padding(.top, 30) }
                }
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(large ? .automatic : .hidden)
        }
        if pinControls { buttons.padding(.top, 12) }
        stepCard(task, work: work)
            .padding(.top, 10)
    }

    /// The round's ring, draining as it runs (or the break's), its time
    /// left in light tabular figures, rolling, and what comes after it.
    private func ring(_ round: Pomodoro, resting: Bool, compact: Bool) -> some View {
        let left = round.remaining(at: now)
        let fraction = round.remainingFraction(at: now)
        let after = resting ? "Next · Round \(min(Pomodoro.rounds, round.round + 1)) of \(Pomodoro.rounds)"
            : round.isFinished(at: now) ? "All rounds done"
            : round.round >= Pomodoro.rounds ? "Last round" : "5 min break next"
        let large = dynamicTypeSize.isAccessibilitySize
        let sweep: Animation? = round.isPaused || style.reduceMotion ? nil : .linear(duration: 1)
        let track = ZStack {
            Circle()
                .stroke(FocusInk.track, lineWidth: 6)
                .padding(6)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(FocusInk.text, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(6)
                // As on the Mac: a new phase sweeps, and a break drains on
                // between the seconds. A round's end moves about half a point
                // a second, so it steps rather than be drawn at every frame.
                .animation(sweep, value: round.label)
                .animation(resting ? sweep : nil, value: fraction)
        }
        let clock = Text(Pomodoro.clock(left))
            .font(.system(size: min(timerSize, 96), weight: .light).monospacedDigit())
            .tracking(-2.8)
            .foregroundStyle(FocusInk.text)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .contentTransition(style.reduceMotion ? .identity : .numericText(countsDown: true))
            .animation(style.fading(OLStyle.snappy), value: Int(left.rounded(.up)))
        return VStack(spacing: 12) {
            if large { phaseTitle(round) }
            if compact {
                HStack(spacing: 12) {
                    track.frame(width: 60, height: 60)
                    clock
                }
            } else {
                ZStack {
                    track
                    VStack(spacing: 4) {
                        if !large { phaseTitle(round) }
                        clock
                        if !large { nextPhase(after) }
                    }
                    .padding(.horizontal, 28)
                }
                .aspectRatio(1, contentMode: .fit)
            }
            if large { nextPhase(after) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("focus.timer")
        .accessibilityLabel(resting ? "Break" : round.isPaused ? "Paused" : "Focus")
        .accessibilityValue("\(Pomodoro.clock(left)) left, \(after)")
    }

    private func phaseTitle(_ round: Pomodoro) -> some View {
        Text(round.roundTitle)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(FocusInk.text.opacity(0.86))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func nextPhase(_ text: String) -> some View {
        Text(text)
            .font(OLFont.meta)
            .foregroundStyle(FocusInk.text.opacity(0.72))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity)
    }

    /// The four rounds: done ones filled, the one on now a wider pill that
    /// fills in as it starts.
    private func dots(_ round: Pomodoro) -> some View {
        HStack(spacing: 6) {
            ForEach(1...Pomodoro.rounds, id: \.self) { index in
                let current = index == round.round && round.phase == .focus && !round.isFinished(at: now)
                let done = index < round.round || (index == round.round && (round.phase == .rest || round.isFinished(at: now)))
                Capsule()
                    .fill(done || current ? FocusInk.text : FocusInk.dotOff)
                    .frame(width: current ? 18 : 8, height: 8)
            }
        }
        .animation(style.animation(OLStyle.snappy), value: "\(round.round)\(round.phase)")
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
                    .contentShape([.interaction, .hoverEffect], .circle)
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

    /// The step in hand, "Outline the three themes · Step 4 of 5", whose
    /// ring ticks it off; with no steps left, the task itself.
    private func stepCard(_ task: Block, work: PhoneWork) -> some View {
        let steps = library.subtasks(of: task).sorted { $0.sortIndex < $1.sortIndex }
        let open = if let tick {
            steps.firstIndex { $0.id == tick.id }
        } else {
            steps.firstIndex { !$0.isCompleted && !env.actions.isClosing($0.id) }
        }
        let item = open.map { steps[$0] } ?? task
        let closing = tick?.id == item.id || env.actions.isClosing(item.id)
        let large = dynamicTypeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 12))
        return HStack(spacing: 12) {
            OLCheckbox(closing || item.isCompleted ? .done : .open, size: 20, title: item.displayTitle) {
                guard tick == nil else { return }
                if !closing && !item.isCompleted {
                    tick = Tick(id: item.id, work: work, finishes: open == nil)
                }
                env.actions.toggle(item)
            }
            .accessibilityIdentifier(open == nil ? "working.done" : "focus.step")
            layout {
                Text(item.displayTitle)
                    .font(.subheadline)
                    .foregroundStyle(FocusInk.text)
                    // Above the pinned controls the timer can scroll.
                    // Let the step use that extra space in portrait.
                    .lineLimit(large && verticalSizeClass != .compact ? 3 : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(item.id)
                    .transition(.opacity)
                if let open {
                    Text("Step \(open + 1) of \(steps.count)")
                        .rollingCount(open + 1)
                        .font(OLFont.meta.monospacedDigit())
                        .foregroundStyle(FocusInk.text.opacity(0.6))
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, large ? 8 : 0)
        .frame(minHeight: 56)
        .background(FocusInk.card, in: .rect(cornerRadius: large ? 22 : 28))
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
                    .contentShape(.hoverEffect, .circle)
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
                .contentShape([.interaction, .hoverEffect], .circle)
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
